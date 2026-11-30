import AppKit
import Combine
import Foundation

// MARK: - 本地文件中转（硬链接暂存）
//
// 设计目标（2026-10-20 用户需求）：
//   · 把常用文件拖进中转站，随取随用，不复制一份新的数据；
//   · 同一卷上优先用**硬链接**（link(2)）：磁盘只占一份，原地修改两边同步；
//   · 跨卷（外置盘/U 盘）无法硬链 → 自动降级为拷贝，并在 UI 上标注「副本」，不假装是硬链；
//   · 目录无法硬链 → 用符号链接（同样不复制数据），标注「链接目录」；
//   · 拖出去 = 把暂存路径交给 Finder（拖到别处默认复制该文件，内容与原件同源）。
//
// 暂存位置：Application Support/FrsetNext/transfer-local/<uuid>/<原文件名>
// 索引：transfer-local/index.json（只存元数据，不存内容）

/// 暂存目录的纯静态路径：任何地方都可安全读取，**不触发单例初始化**。
/// 之前 `stagedURL` 走 `LocalTransferStore.shared.stagingRoot`，而单例 init 里
/// `pruneMissing()` 又会读 `stagedURL` → dispatch_once 重入 → SIGTRAP（面板一开就崩）。
public enum LocalTransferPaths {
    public static let root: URL = {
        let base = AppDirectories.base.appendingPathComponent("transfer-local", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }()
}

public struct LocalTransferItem: Identifiable, Codable, Equatable {
    public enum Mode: String, Codable {
        case hardlink
        case symlink
        case copy
        /// 局域网直传（手机扫码上传）——数据是真实的独立文件，不是链接
        case upload

        public var label: String {
            switch self {
            case .hardlink: return "链接"
            case .symlink: return "目录链接"
            case .copy: return "副本"
            case .upload: return "手机上传"
            }
        }

        public var symbol: String {
            switch self {
            case .hardlink: return "link"
            case .symlink: return "folder.badge.questionmark"
            case .copy: return "doc.on.doc"
            case .upload: return "iphone.and.arrow.forward"
            }
        }
    }

    public let id: String
    public let name: String
    /// 相对 transfer-local 的路径（<uuid>/<name>）
    public let relativePath: String
    public let originalPath: String
    public let size: Int64
    public var addedAt: Double
    public let mode: Mode

    public var stagedURL: URL { LocalTransferPaths.root.appendingPathComponent(relativePath) }

    // v126（性能审计 F2117/F2118）：字节格式化器复用——sizeText 是列表每行都要求值的计算
    // 属性，`ByteCountFormatter.string(fromByteCount:countStyle:)` 这个类方法内部每次都
    // 新建 formatter。改为 static 实例复用。
    private static let byteFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        return f
    }()

    public var sizeText: String {
        size > 0 ? Self.byteFormatter.string(fromByteCount: size) : "—"
    }

    // v126（性能审计 F2117/F2118）：DateFormatter 复用——addedText 是中转列表每行都要
    // 求值的计算属性，原实现每次 new 一个 DateFormatter。提为 static 缓存。
    private static let addedTextFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter
    }()

    public var addedText: String {
        Self.addedTextFormatter.string(from: Date(timeIntervalSince1970: addedAt))
    }
}

public final class LocalTransferStore: ObservableObject {

    public static let shared = LocalTransferStore()

    @Published public private(set) var items: [LocalTransferItem] = []
    @Published public private(set) var lastMessage: String = ""
    @Published public private(set) var lastError: String?

    /// 暂存根目录
    public let stagingRoot: URL

    private let indexURL: URL
    private let queue = DispatchQueue(label: "frset.transfer.local", qos: .userInitiated)
    private var pendingPersist: DispatchWorkItem?
    private var retentionTimer: Timer?
    private var pendingAutoStagePaths = Set<String>()

    private init() {
        stagingRoot = LocalTransferPaths.root
        indexURL = LocalTransferPaths.root.appendingPathComponent("index.json")
        load()
        pruneMissing()
    }

    // MARK: 索引

    private func load() {
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? JSONDecoder().decode([LocalTransferItem].self, from: data) else {
            items = []
            return
        }
        items = decoded.sorted { $0.addedAt > $1.addedAt }
    }

    private func persist() {
        pendingPersist?.cancel()
        let snapshot = items
        let destination = indexURL
        let work = DispatchWorkItem {
            do {
                let data = try JSONEncoder().encode(snapshot)
                try data.write(to: destination, options: .atomic)
            } catch {
                Log.error("TransferDock", "保存中转索引失败：\(error.localizedDescription)")
            }
        }
        pendingPersist = work
        queue.async(execute: work)
    }

    /// 暂存文件被用户从 Finder 删掉后，索引里不再保留幽灵条目
    private func pruneMissing() {
        queue.async {
            let snapshot = DispatchQueue.main.sync { self.items }
            let missing = Set(snapshot.filter { !FileManager.default.fileExists(atPath: $0.stagedURL.path) }.map(\.id))
            let indexed = DispatchQueue.main.sync {
                if !missing.isEmpty {
                    self.items.removeAll { missing.contains($0.id) }
                    self.persist()
                }
                return Set(self.items.map {
                    $0.relativePath.split(separator: "/", maxSplits: 1).first.map(String.init) ?? ""
                })
            }
            self.pruneOrphanDirectories(indexed: indexed)
        }
    }

    /// 2026-11-26（存储治理）：反向清理——索引里已经没有、但磁盘上残留的孤儿暂存目录。
    /// 场景：index.json 被重置/损坏后，历史暂存目录永远没人认领，白占磁盘。
    /// 安全边界：只回收「目录内没有任何常规文件」的孤儿（纯符号链接 / 空目录 /
    /// 只剩子目录壳），有真实文件的目录一律保留——那是用户拖进来的数据，宁留勿删。
    private func pruneOrphanDirectories(indexed: Set<String>) {
        let root = stagingRoot
        let fm = FileManager.default
        guard let dirs = try? fm.contentsOfDirectory(atPath: root.path) else { return }
        var removedDirs = 0
        for name in dirs where !indexed.contains(name) {
            let dir = root.appendingPathComponent(name, isDirectory: true)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue else { continue }
            var canRemove = true
            let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
            guard let entries = fm.enumerator(at: dir, includingPropertiesForKeys: Array(keys),
                errorHandler: { _, _ in canRemove = false; return false }) else { continue }
            // 递归删除前遍历全部子目录；只看第一层会漏掉嵌套目录中的用户文件。
            for case let entry as URL in entries {
                guard let values = try? entry.resourceValues(forKeys: keys) else {
                    canRemove = false
                    break
                }
                if values.isSymbolicLink != true && values.isDirectory != true {
                    canRemove = false
                    break
                }
            }
            guard canRemove else { continue }
            if (try? fm.removeItem(at: dir)) != nil { removedDirs += 1 }
        }
        if removedDirs > 0 {
            Log.info("TransferDock", "中转站孤儿目录回收：\(removedDirs) 个（索引外且无真实文件）")
        }
    }

    // MARK: 加入

    /// 文件 I/O 在暂存队列执行，主线程发布后回传实际成功条数。
    public func add(urls: [URL], completion: @escaping (Int) -> Void) {
        StatisticsManager.shared.record(.fileTransferSend)
        queue.async {
            var added: [LocalTransferItem] = []
            var failures: [String] = []
            let fm = FileManager.default

            for url in urls {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let normalized = url.standardizedFileURL
                guard fm.fileExists(atPath: normalized.path) else {
                    failures.append("\(url.lastPathComponent)：文件不存在")
                    continue
                }

                let id = UUID().uuidString
                let dir = self.stagingRoot.appendingPathComponent(id, isDirectory: true)
                do {
                    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                    let dest = dir.appendingPathComponent(normalized.lastPathComponent)
                    let mode = try self.stage(from: normalized, to: dest)
                    let size = Self.sizeOf(normalized)
                    let item = LocalTransferItem(id: id,
                                                 name: normalized.lastPathComponent,
                                                 relativePath: "\(id)/\(normalized.lastPathComponent)",
                                                 originalPath: normalized.path,
                                                 size: size,
                                                 addedAt: Date().timeIntervalSince1970,
                                                 mode: mode)
                    added.append(item)
                } catch {
                    try? fm.removeItem(at: dir)
                    failures.append("\(url.lastPathComponent)：\(error.localizedDescription)")
                }
            }

            DispatchQueue.main.async {
                self.lastError = failures.isEmpty ? nil : failures.joined(separator: "\n")
                if !added.isEmpty {
                    self.items.insert(contentsOf: added.reversed(), at: 0)
                    self.persist()
                    self.lastMessage = added.count == 1
                        ? "已暂存 \(added[0].name)（\(added[0].mode.label)）"
                        : "已暂存 \(added.count) 个文件"
                    NotificationCenter.default.post(name: .localTransferDidChange, object: nil)
                }
                completion(added.count)
            }
        }
    }

    /// 与剪贴板保持相同的复制顺序；原路径和暂存路径都认作同一文件。
    /// 需要在主线程调用（改 @Published）。
    public func autoStage(urls: [URL], completion: @escaping (Int, String?) -> Void) {
        var candidates: [URL] = []
        var seen = Set<String>()
        var touched = false
        for url in urls {
            let normalized = url.standardizedFileURL
            guard seen.insert(normalized.path).inserted else { continue }
            if pendingAutoStagePaths.contains(normalized.path) { continue }
            if let index = items.firstIndex(where: {
                $0.originalPath == normalized.path || $0.stagedURL.standardizedFileURL.path == normalized.path
            }) {
                items[index].addedAt = Date().timeIntervalSince1970
                touched = true
                continue
            }
            candidates.append(normalized)
        }
        if touched {
            items.sort { $0.addedAt > $1.addedAt }
            persist()
            NotificationCenter.default.post(name: .localTransferDidChange, object: nil)
        }
        guard !candidates.isEmpty else { completion(0, nil); return }
        let paths = Set(candidates.map(\.path))
        pendingAutoStagePaths.formUnion(paths)
        add(urls: candidates) { count in
            self.pendingAutoStagePaths.subtract(paths)
            if count > 0 {
                Log.info("TransferDock", "剪贴板文件自动暂存 \(count) 个")
            }
            completion(count, self.lastError)
        }
    }

    /// 手机扫码上传进来的文件：数据已经落在临时目录，直接**移入**暂存（不是链接、不留副本）。
    /// 需要在主线程调用（改 @Published + 发通知）。
    public func addUploads(_ entries: [(name: String, tempURL: URL)], source: String = "手机",
                           completion: @escaping (Int) -> Void) {
        queue.async {
            var added: [LocalTransferItem] = []
            var failures: [String] = []
            let fm = FileManager.default

            for entry in entries {
                let id = UUID().uuidString
                let dir = self.stagingRoot.appendingPathComponent(id, isDirectory: true)
                do {
                    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                    let dest = dir.appendingPathComponent(entry.name)
                    do {
                        try fm.moveItem(at: entry.tempURL, to: dest)
                    } catch {
                        // 临时目录与 Application Support 不同卷时 move 会失败 → 拷贝后删源
                        try fm.copyItem(at: entry.tempURL, to: dest)
                        try? fm.removeItem(at: entry.tempURL)
                    }
                    let size = Self.sizeOf(dest)
                    added.append(LocalTransferItem(id: id,
                                                   name: entry.name,
                                                   relativePath: "\(id)/\(entry.name)",
                                                   originalPath: entry.tempURL.path,
                                                   size: size,
                                                   addedAt: Date().timeIntervalSince1970,
                                                   mode: .upload))
                } catch {
                    try? fm.removeItem(at: dir)
                    failures.append("\(entry.name)：\(error.localizedDescription)")
                }
            }

            DispatchQueue.main.async {
                self.lastError = failures.isEmpty ? nil : failures.joined(separator: "\n")
                if !added.isEmpty {
                    self.items.insert(contentsOf: added.reversed(), at: 0)
                    self.persist()
                    self.lastMessage = added.count == 1
                        ? "\(source)上传了 \(added[0].name)"
                        : "\(source)上传了 \(added.count) 个文件"
                    NotificationCenter.default.post(name: .localTransferDidChange, object: nil)
                }
                completion(added.count)
            }
        }
    }

    /// 建链：硬链接优先；目录走符号链接；跨卷/不支持时降级拷贝。
    private func stage(from source: URL, to dest: URL) throws -> LocalTransferItem.Mode {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        fm.fileExists(atPath: source.path, isDirectory: &isDir)

        if isDir.boolValue {
            // 目录不能硬链；符号链接保持「不复制数据」的语义
            try fm.createSymbolicLink(at: dest, withDestinationURL: source)
            return .symlink
        }

        do {
            try fm.linkItem(at: source, to: dest)
            return .hardlink
        } catch {
            // EXDEV（跨卷）/ 文件系统不支持硬链 → 拷贝
            try fm.copyItem(at: source, to: dest)
            return .copy
        }
    }

    private static func sizeOf(_ url: URL) -> Int64 {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey]),
              values.isDirectory != true else { return 0 }
        return Int64(values.fileSize ?? 0)
    }

    // MARK: 移除/打开

    public func startRetentionCleanup() {
        retentionTimer?.invalidate()
        retentionTimer = nil
        guard TransferDockPref.retentionDays > 0 else { return }
        Log.info("TransferDock", "保留期清理已启动：\(TransferDockPref.retentionDays) 天，每小时执行")
        retentionTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            self?.pruneExpired()
        }
        RunLoop.main.add(retentionTimer!, forMode: .common)
        pruneExpired()
    }

    public func pruneExpired(completion: ((ClipboardPruneResult) -> Void)? = nil) {
        let days = TransferDockPref.retentionDays
        guard days > 0 else { completion?(.none); return }
        let cutoff = Date().addingTimeInterval(-Double(days) * 86_400).timeIntervalSince1970
        remove(items.filter { $0.addedAt < cutoff }, completion: completion)
    }

    public func remove(_ targets: [LocalTransferItem], completion: ((ClipboardPruneResult) -> Void)? = nil) {
        queue.async {
            var removed = Set<String>()
            var failures: [String] = []
            for item in targets {
                do {
                    try FileManager.default.trashItem(at: self.stagingRoot.appendingPathComponent(item.id), resultingItemURL: nil)
                    removed.insert(item.id)
                } catch { failures.append("\(item.name)：\(error.localizedDescription)") }
            }
            DispatchQueue.main.async {
                self.lastError = failures.isEmpty ? nil : failures.joined(separator: "\n")
                if !removed.isEmpty {
                    self.items.removeAll { removed.contains($0.id) }
                    self.persist()
                    self.lastMessage = "已移出 \(removed.count) 项到废纸篓"
                    Log.info("TransferDock", self.lastMessage)
                    NotificationCenter.default.post(name: .localTransferDidChange, object: nil)
                }
                completion?(ClipboardPruneResult(removed: removed.count, reclaimedBytes: 0))
            }
        }
    }

    public func remove(_ item: LocalTransferItem) {
        remove([item])
    }

    public func clearAll() {
        remove(items)
    }

    public func reveal(_ item: LocalTransferItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.stagedURL])
    }

    public func open(_ item: LocalTransferItem) {
        NSWorkspace.shared.open(item.stagedURL)
    }

    public func openStagingFolder() {
        NSWorkspace.shared.open(stagingRoot)
    }
}

public extension Notification.Name {
    static let localTransferDidChange = Notification.Name("frset.localTransfer.didChange")
}
