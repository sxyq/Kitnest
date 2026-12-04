import Foundation

// MARK: - 查询条件

public struct ClipboardQuery {
    public var search: String = ""
    public var type: ClipboardItemType? = nil
    /// 仅笔记条目（is_note=1，05 号规格 B6：笔记走同一张表）
    public var noteOnly: Bool = false
    public var favoriteOnly: Bool = false
    /// 仅工具回流条目（is_generated_by_tool=1，05 号规格 B10）
    public var toolGeneratedOnly: Bool = false
    /// 工具回流来源关键词（过滤项 .color → "colorpicker"；specs/14 §6，证据不足取来源映射）
    public var generatedSourceKeyword: String? = nil
    /// 代码特征启发式（过滤项 .code；原作为内容特征分类，specs/14 §7 规则未探明，此为 SQL 级近似）
    public var codeLikeOnly: Bool = false
    /// 链接特征：同时命中 type='url' 与「纯文本但内容是链接」的历史条目
    /// （v202：复制链接时系统粘贴板同时带 .string，旧读取逻辑把它存成了 text，
    /// 「链接」分类因此漏掉绝大多数历史数据）
    public var urlLikeOnly: Bool = false
    public var fileCategoryMask: Int = 0
    public var tagID: String? = nil
    /// 收藏等级筛选：nil=不限；1/2/3=按 resource_favorites.level 精确匹配（05 号规格 B8：等级收藏）
    public var favoriteLevel: Int? = nil
    /// 标签分组筛选：nil=不限；按 tags.group_id 子查询（05 号规格 B8：标签分组）
    public var tagGroupID: String? = nil
    /// 同一搜索的 fetch/count 共用 OCR 索引匹配，避免重复扫描。
    var precomputedOCRDedupeKeys: Set<String>? = nil
    /// 最近使用：仅最近 24 小时（三栏工作台「最近使用」入口；时间维度与类型/等级正交）
    public var recentOnly: Bool = false
    public var limit: Int = ClipboardRepository.defaultPageSize
    public var offset: Int = 0

    public init(search: String = "",
                type: ClipboardItemType? = nil,
                noteOnly: Bool = false,
                favoriteOnly: Bool = false,
                toolGeneratedOnly: Bool = false,
                generatedSourceKeyword: String? = nil,
                codeLikeOnly: Bool = false,
                urlLikeOnly: Bool = false,
                fileCategoryMask: Int = 0,
                tagID: String? = nil,
                favoriteLevel: Int? = nil,
                tagGroupID: String? = nil,
                recentOnly: Bool = false,
                limit: Int = ClipboardRepository.defaultPageSize,
                offset: Int = 0) {
        self.search = search
        self.type = type
        self.noteOnly = noteOnly
        self.favoriteOnly = favoriteOnly
        self.toolGeneratedOnly = toolGeneratedOnly
        self.generatedSourceKeyword = generatedSourceKeyword
        self.codeLikeOnly = codeLikeOnly
        self.urlLikeOnly = urlLikeOnly
        self.fileCategoryMask = fileCategoryMask
        self.tagID = tagID
        self.favoriteLevel = favoriteLevel
        self.tagGroupID = tagGroupID
        self.recentOnly = recentOnly
        self.limit = limit
        self.offset = offset
    }

    /// 三栏工作台入口：**类型、收藏等级、标签分组是三个正交维度**。
    /// `favoriteOnly` 由调用方显式传入（不再由 `filter == .favorite` 推导），
    /// 这样「文本 + 重要收藏 + 工作分组」能同时生效。
    public init(filter: ClipboardFilterKind, search: String, tagID: String?,
                favoriteOnly: Bool = false,
                favoriteLevel: Int? = nil, tagGroupID: String? = nil,
                recentOnly: Bool = false,
                noteOnlyOverride: Bool? = nil,
                limit: Int = ClipboardRepository.defaultPageSize, offset: Int = 0) {
        let mapping = filter.queryMapping
        self.init(search: search.trimmingCharacters(in: .whitespacesAndNewlines),
                  type: mapping.type, noteOnly: noteOnlyOverride ?? mapping.noteOnly,
                  favoriteOnly: favoriteOnly || filter == .favorite,
                  toolGeneratedOnly: mapping.toolGeneratedOnly,
                  generatedSourceKeyword: mapping.generatedSourceKeyword,
                  codeLikeOnly: mapping.codeLikeOnly, urlLikeOnly: filter == .link,
                  fileCategoryMask: mapping.fileCategoryMask, tagID: tagID,
                  favoriteLevel: favoriteLevel, tagGroupID: tagGroupID,
                  recentOnly: recentOnly,
                  limit: limit, offset: offset)
    }
}

// MARK: - 仓储层

/// clipboard_items 的全部 SQL 收敛在这里；所有值一律走 SQLiteValue 绑定（防注入）。
/// 本类无可变状态，底层 SQLiteDatabase 为 FULLMUTEX 连接，因此可安全跨线程共享。
public final class ClipboardRepository: @unchecked Sendable {

    public static let shared = ClipboardRepository()
    /// 主列表分页大小（UI 有 `loadMore`，默认 200）
    public static let defaultPageSize = 200

    private let db: SQLiteDatabase = DatabaseManager.shared.clipboard

    static let columns = """
        id, type, content, title, subtitle, timestamp, source_app, image_path, thumbnail_path,
        is_generated_by_tool, is_note, is_favorite, source_tool_analytics_id, source_tool_keyword, text_path,
        rich_text_path, full_text_char_count, full_text_line_count, source_input, file_icon_key,
        image_dimension_unit, payload_key, storage_bytes, dedupe_key, alias_title, file_categories
        """

    private static func appendClauses(_ query: ClipboardQuery, clauses: inout [String], values: inout [SQLiteValue]) {
        if let type = query.type {
            clauses.append("type = ?")
            values.append(.text(type.rawValue))
        }
        if query.noteOnly { clauses.append("is_note = 1") }
        if query.favoriteOnly { clauses.append("is_favorite = 1") }
        if query.fileCategoryMask != 0 {
            clauses.append("(file_categories & ?) != 0")
            values.append(.int(Int64(query.fileCategoryMask)))
        }
        if query.toolGeneratedOnly { clauses.append("is_generated_by_tool = 1") }
        if let keyword = query.generatedSourceKeyword {
            clauses.append("source_tool_keyword = ?")
            values.append(.text(keyword))
        }
        if query.urlLikeOnly {
            // v202：链接分类 = 原始 .url 条目 + 内容本身是链接的文本条目
            clauses.append("""
                (type = 'url'
                 OR content LIKE 'http://%'
                 OR content LIKE 'https://%'
                 OR content LIKE 'www.%')
                """)
        }
        if query.codeLikeOnly {
            // v202：代码过滤收紧——必须多行，且命中代码特征；
            // 旧规则只要出现 `;` 或 `{` 就把整段文案算代码，误判太多。
            // 单行极短代码（如 `let a = 1`）不再进代码分类，优先保证准确率。
            clauses.append("""
                (instr(content, char(10)) > 0
                 AND (content LIKE '%func %'
                      OR content LIKE '%class %'
                      OR content LIKE '%struct %'
                      OR content LIKE '%import %'
                      OR content LIKE '%def %'
                      OR content LIKE '%const %'
                      OR content LIKE '%let %'
                      OR content LIKE '%var %'
                      OR content LIKE '%function %'
                      OR content LIKE '%=>%'
                      OR content LIKE '%</%'
                      OR content LIKE '%<?php%'
                      OR content LIKE '%#include%'
                      OR content LIKE '%SELECT %'
                      OR content LIKE '%{%'))
                """)
        }
        if let tagID = query.tagID {
            clauses.append(#"dedupe_key IN (SELECT item_dedupe_key FROM clipboard_item_tags WHERE tag_id = ?)"#)
            values.append(.text(tagID))
        }
        // 收藏等级筛选：通过 resource_favorites.level 关联（与 is_favorite 兼容字段独立）
        if let level = query.favoriteLevel {
            clauses.append(#"dedupe_key IN (SELECT resource_id FROM resource_favorites WHERE resource_type='clipboard' AND level = ?)"#)
            values.append(.int(Int64(level)))
        }
        // 标签分组筛选：通过 tags.group_id 子查询
        if let groupID = query.tagGroupID {
            clauses.append(#"dedupe_key IN (SELECT cit.item_dedupe_key FROM clipboard_item_tags cit JOIN tags t ON cit.tag_id = t.id WHERE t.group_id = ?)"#)
            values.append(.text(groupID))
        }
        // 最近使用：24 小时窗口（三栏工作台「最近使用」；与类型/等级/分组正交）
        if query.recentOnly {
            clauses.append("timestamp >= ?")
            values.append(.real(Date().timeIntervalSince1970 - 86_400))
        }
        if !query.search.isEmpty {
            let pattern = SQLiteValue.text("%" + Self.escapeLike(query.search) + "%")
            var conditions = [#"content LIKE ? ESCAPE '\'"#, #"title LIKE ? ESCAPE '\'"#, #"alias_title LIKE ? ESCAPE '\'"#]
            values.append(contentsOf: [pattern, pattern, pattern])
            // B11：搜索同样覆盖图片条目的 OCR 文本（OCR 结果以文件落盘，见 ClipboardOCRTextStorage）
            let ocrKeys = query.precomputedOCRDedupeKeys
                ?? ClipboardOCRTextStorage.matchingDedupeKeys(query: query.search)
            if !ocrKeys.isEmpty {
                let placeholders = Array(repeating: "?", count: ocrKeys.count).joined(separator: ",")
                conditions.append("dedupe_key IN (\(placeholders))")
                values.append(contentsOf: ocrKeys.map { SQLiteValue.text($0) })
            }
            clauses.append("(" + conditions.joined(separator: " OR ") + ")")
        }
    }

    // MARK: 读

    public func fetch(_ query: ClipboardQuery) -> [ClipboardItem] {
        var sql = "SELECT \(Self.columns) FROM clipboard_items"
        var values: [SQLiteValue] = []
        var clauses: [String] = []
        Self.appendClauses(query, clauses: &clauses, values: &values)
        if !clauses.isEmpty { sql += " WHERE " + clauses.joined(separator: " AND ") }
        sql += " ORDER BY timestamp DESC, id DESC LIMIT ? OFFSET ?"
        values.append(contentsOf: [.int(Int64(query.limit)), .int(Int64(query.offset))])

        do {
            var items = try db.query(sql, values, transform: Self.makeItem)
            TagStore.shared.attachTags(to: &items)
            return items
        } catch {
            Log.error("clipboard", "查询失败: \(error)")
            return []
        }
    }

    public func count(_ query: ClipboardQuery) -> Int {
        var sql = "SELECT COUNT(*) AS n FROM clipboard_items"
        var values: [SQLiteValue] = []
        var clauses: [String] = []
        Self.appendClauses(query, clauses: &clauses, values: &values)
        if !clauses.isEmpty { sql += " WHERE " + clauses.joined(separator: " AND ") }
        return Int((try? db.scalarInt(sql, values)) ?? 0)
    }

    // MARK: 侧栏计数（v287 三栏工作台：「显示条目数量」）

    /// 侧栏各入口的条目数。全部走 COUNT/GROUP BY，不把历史记录载入内存。
    public struct SidebarCounts: Equatable, Sendable {
        public var total = 0
        public var recent = 0
        public var favoriteAll = 0
        public var levels: [Int: Int] = [1: 0, 2: 0, 3: 0]
        public var notes = 0
        public var perTag: [String: Int] = [:]
        public var perGroup: [String: Int] = [:]
        public init() {}
        public static let empty = SidebarCounts()
    }

    /// 一次取齐侧栏全部计数（单次加锁，6 条聚合查询）。
    public func sidebarCounts() -> SidebarCounts {
        db.accessLock.lock(); defer { db.accessLock.unlock() }
        var result = SidebarCounts()
        result.total = Int((try? db.scalarInt("SELECT COUNT(*) FROM clipboard_items")) ?? 0)
        result.recent = Int((try? db.scalarInt(
            "SELECT COUNT(*) FROM clipboard_items WHERE timestamp >= ?",
            [.real(Date().timeIntervalSince1970 - 86_400)])) ?? 0)
        result.notes = Int((try? db.scalarInt(
            "SELECT COUNT(*) FROM clipboard_items WHERE is_note = 1")) ?? 0)
        // 收藏：JOIN 剪贴板表，孤儿收藏行（条目已删）不计入
        if let rows = try? db.query("""
            SELECT rf.level AS level, COUNT(*) AS n
              FROM resource_favorites rf
              JOIN clipboard_items ci ON ci.dedupe_key = rf.resource_id
             WHERE rf.resource_type = 'clipboard'
             GROUP BY rf.level
            """) {
            for row in rows {
                let level = Int(row.int("level"))
                let n = Int(row.int("n"))
                result.levels[level] = n
                result.favoriteAll += n
            }
        }
        // 每个标签的条目数
        if let rows = try? db.query("""
            SELECT t.id AS tag_id, COUNT(DISTINCT cit.item_dedupe_key) AS n
              FROM clipboard_item_tags cit JOIN tags t ON cit.tag_id = t.id
             GROUP BY t.id
            """) {
            for row in rows {
                if let id = row.string("tag_id") { result.perTag[id] = Int(row.int("n")) }
            }
        }
        // 每个分组的条目数（组内标签去重后按条目计）
        if let rows = try? db.query("""
            SELECT t.group_id AS group_id, COUNT(DISTINCT cit.item_dedupe_key) AS n
              FROM clipboard_item_tags cit JOIN tags t ON cit.tag_id = t.id
             WHERE t.group_id IS NOT NULL
             GROUP BY t.group_id
            """) {
            for row in rows {
                if let id = row.string("group_id") { result.perGroup[id] = Int(row.int("n")) }
            }
        }
        return result
    }

    /// 按去重键取条目（去重命中 / 编辑前刷新用）
    public func item(dedupeKey: String) -> ClipboardItem? {
        guard let row = try? db.query(
            "SELECT \(Self.columns) FROM clipboard_items WHERE dedupe_key = ? LIMIT 1",
            [.text(dedupeKey)]).first else { return nil }
        var items = [Self.makeItem(row)]
        TagStore.shared.attachTags(to: &items)
        return items.first
    }

    public func exists(dedupeKey: String) -> Bool {
        ((try? db.scalarInt("SELECT COUNT(*) FROM clipboard_items WHERE dedupe_key = ?", [.text(dedupeKey)])) ?? 0) > 0
    }

    // MARK: 写

    /// 新增条目（字段与 schema 严格对应）
    public func insert(_ item: ClipboardItem) -> Bool {
        let sql = """
            INSERT INTO clipboard_items (
                id, type, content, title, subtitle, timestamp, source_app, image_path, thumbnail_path,
                is_generated_by_tool, is_note, is_favorite, source_tool_analytics_id, source_tool_keyword, text_path,
                rich_text_path, full_text_char_count, full_text_line_count, source_input, file_icon_key,
                image_dimension_unit, payload_key, storage_bytes, dedupe_key, alias_title, file_categories
            ) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
            """
        do {
            try db.run(sql, Self.bindings(item))
            return true
        } catch {
            // UNIQUE(dedupe_key) 冲突按"已存在"处理，交给上层刷新时间戳
            Log.warn("clipboard", "插入失败（可能去重冲突）: \(error)")
            return false
        }
    }

    /// 重复内容：更新时间戳置顶（去重置顶，05 号规格 B2）
    public func touch(dedupeKey: String, timestamp: Date = Date()) {
        try? db.run("UPDATE clipboard_items SET timestamp = ? WHERE dedupe_key = ?",
                    [.real(timestamp.timeIntervalSince1970), .text(dedupeKey)])
    }

    /// 编辑保存：回写 content + 长文本落盘元数据 + 占用统计
    public func updateContent(dedupeKey: String,
                              content: String,
                              textPath: String?,
                              richTextPath: String?,
                              charCount: Int?,
                              lineCount: Int?,
                              storageBytes: Int,
                              aliasTitle: String?) -> Bool {
        let shouldUpdateAlias = aliasTitle != nil
        let storedAlias = aliasTitle.flatMap {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0
        }
        do {
            try db.run("""
            UPDATE clipboard_items
               SET content = ?, text_path = ?, full_text_char_count = ?,
                   rich_text_path = ?, full_text_line_count = ?, storage_bytes = ?, title = ?,
                   alias_title = CASE WHEN ? THEN ? ELSE alias_title END
             WHERE dedupe_key = ?
            """, [.text(content),
                  textPath.map { SQLiteValue.text($0) } ?? .null,
                  charCount.map { SQLiteValue.int(Int64($0)) } ?? .null,
                  richTextPath.map { SQLiteValue.text($0) } ?? .null,
                  lineCount.map { SQLiteValue.int(Int64($0)) } ?? .null,
                  .int(Int64(storageBytes)),
                  .text(content.firstLineBrief),
                  .int(shouldUpdateAlias ? 1 : 0),
                  storedAlias.map(SQLiteValue.text) ?? .null,
                  .text(dedupeKey)])
            return true
        } catch {
            Log.error("clipboard", "保存正文失败: \(error)")
            return false
        }
    }

    /// 已存状态沿用 is_note，与收藏标记分别保留。
    @discardableResult
    public func updateNote(dedupeKey: String, isNote: Bool) -> Bool {
        do {
            try db.run("UPDATE clipboard_items SET is_note = ? WHERE dedupe_key = ?",
                        [.int(isNote ? 1 : 0), .text(dedupeKey)])
            return true
        } catch {
            Log.error("clipboard", "已存状态保存失败: \(error)")
            return false
        }
    }

    @discardableResult
    public func updateFavorite(dedupeKey: String, isFavorite: Bool) -> Bool {
        FavoritesStore.shared.setClipboard(dedupeKey: dedupeKey, favorite: isFavorite)
    }

    // MARK: 删

    /// 删除条目并回收其全部落盘文件
    @discardableResult
    public func delete(dedupeKey: String, onFailure: ((String) -> Void)? = nil,
                       onReclaimedBytes: ((Int64) -> Void)? = nil) -> Bool {
        db.accessLock.lock(); defer { db.accessLock.unlock() }
        let fm = FileManager.default
        var copies: [(original: URL, saved: URL)] = []
        var reclaimed: Int64 = 0
        var temporaryDirectory: URL?
        defer {
            if let temporaryDirectory {
                do { try fm.removeItem(at: temporaryDirectory) }
                catch { Log.warn("clipboard", "清理临时附件失败：\(error.localizedDescription)") }
            }
        }
        do {
            guard let row = try db.query(
                "SELECT image_path, thumbnail_path, text_path, rich_text_path FROM clipboard_items WHERE dedupe_key = ? LIMIT 1",
                [.text(dedupeKey)]).first else { return false }
            var paths = Set(["image_path", "thumbnail_path", "text_path", "rich_text_path"].compactMap { row.string($0) })
            paths.insert(ClipboardOCRTextStorage.relativePath(dedupeKey: dedupeKey))
            let stage = fm.temporaryDirectory.appendingPathComponent("kitnest-clipboard-delete-\(UUID().uuidString)", isDirectory: true)
            for path in paths {
                // 2026-11-27：旧历史200条中229/438个附件已不存在，无需再查共享引用。
                let original = ClipboardFileStore.url(forRelativePath: path)
                if !fm.fileExists(atPath: original.path) { continue }
                let shared = try db.scalarInt("""
                    SELECT COUNT(*) FROM clipboard_items WHERE dedupe_key != ?
                    AND (image_path = ? OR thumbnail_path = ? OR text_path = ? OR rich_text_path = ?)
                    """, [.text(dedupeKey)] + Array(repeating: .text(path), count: 4))
                if shared > 0 { continue }
                if temporaryDirectory == nil {
                    try fm.createDirectory(at: stage, withIntermediateDirectories: true)
                    temporaryDirectory = stage
                }
                let saved = stage.appendingPathComponent(UUID().uuidString)
                try fm.copyItem(at: original, to: saved)
                copies.append((original, saved))
                reclaimed += (try fm.attributesOfItem(atPath: original.path)[.size] as? NSNumber)?.int64Value ?? 0
            }
            try db.transaction { database in
                for copy in copies { try fm.removeItem(at: copy.original) }
                try database.run("DELETE FROM clipboard_items WHERE dedupe_key = ?", [.text(dedupeKey)])
                try database.run("DELETE FROM clipboard_item_tags WHERE item_dedupe_key = ?", [.text(dedupeKey)])
                try database.run("DELETE FROM resource_favorites WHERE resource_type='clipboard' AND resource_id=?", [.text(dedupeKey)])
            }
        } catch {
            var message = error.localizedDescription
            for copy in copies where !fm.fileExists(atPath: copy.original.path) {
                do { try fm.copyItem(at: copy.saved, to: copy.original) }
                catch { message += "；附件恢复失败 \(copy.original.lastPathComponent)：\(error.localizedDescription)" }
            }
            onFailure?(message)
            Log.error("clipboard", "删除失败: \(error)")
            return false
        }
        // 移除 OCR 内存索引，附件已由同一删除流程回收。
        ClipboardOCRTextStorage.remove(dedupeKey: dedupeKey)
        TagStore.shared.removeMapping(for: dedupeKey)
        onReclaimedBytes?(reclaimed)
        return true
    }

    func unsavedCount() throws -> Int {
        Int(try db.scalarInt("SELECT COUNT(*) FROM clipboard_items WHERE is_note = 0 AND is_favorite = 0"))
    }

    public func unsavedHistory() throws -> [ClipboardItem] {
        try db.query("SELECT \(Self.columns) FROM clipboard_items WHERE is_note = 0 AND is_favorite = 0", transform: Self.makeItem)
    }

    public func savedCount() throws -> Int {
        Int(try db.scalarInt("SELECT COUNT(*) FROM clipboard_items WHERE is_note = 1 OR is_favorite = 1"))
    }

    // MARK: 清理辅助（双调度器共用）

    /// 早于 cutoff 的条目（时间保留期用）
    public func rowsOlderThan(_ cutoff: Date, limit: Int = 200) -> [ClipboardItem] {
        (try? db.query(
            "SELECT \(Self.columns) FROM clipboard_items WHERE timestamp < ? AND is_note = 0 AND is_favorite = 0 ORDER BY timestamp ASC LIMIT ?",
            [.real(cutoff.timeIntervalSince1970), .int(Int64(limit))], transform: Self.makeItem)) ?? []
    }

    /// 最旧的若干条（容量超限用）
    public func oldestRows(limit: Int = 200) -> [ClipboardItem] {
        (try? db.query(
            "SELECT \(Self.columns) FROM clipboard_items WHERE is_note = 0 AND is_favorite = 0 ORDER BY timestamp ASC LIMIT ?",
            [.int(Int64(limit))], transform: Self.makeItem)) ?? []
    }

    public func totalStorageBytes() -> Int64 {
        (try? db.scalarInt("SELECT COALESCE(SUM(storage_bytes), 0) FROM clipboard_items")) ?? 0
    }


    // MARK: 映射

    public static func makeItem(_ row: [String: SQLiteValue]) -> ClipboardItem {
        let type = ClipboardItemType(rawValue: row.string("type") ?? "text") ?? .text
        return ClipboardItem(
            id: row.string("id") ?? UUID().uuidString,
            type: type,
            content: row.string("content"),
            title: row.string("title"),
            subtitle: row.string("subtitle"),
            timestamp: Date(timeIntervalSince1970: row.real("timestamp")),
            sourceApp: row.string("source_app"),
            imagePath: row.string("image_path"),
            thumbnailPath: row.string("thumbnail_path"),
            isGeneratedByTool: row.bool("is_generated_by_tool"),
            isNote: row.bool("is_note"),
            sourceToolAnalyticsId: row.string("source_tool_analytics_id"),
            sourceToolKeyword: row.string("source_tool_keyword"),
            textPath: row.string("text_path"),
            richTextPath: row.string("rich_text_path"),
            fullTextCharCount: row.int("full_text_char_count") > 0 ? Int(row.int("full_text_char_count")) : nil,
            fullTextLineCount: row.int("full_text_line_count") > 0 ? Int(row.int("full_text_line_count")) : nil,
            sourceInput: row.string("source_input"),
            fileIconKey: row.string("file_icon_key"),
            imageDimensionUnit: row.string("image_dimension_unit"),
            payloadKey: row.string("payload_key"),
            storageBytes: Int(row.int("storage_bytes")),
            dedupeKey: row.string("dedupe_key") ?? "",
            aliasTitle: row.string("alias_title"),
            tagIDs: [],
            isFavorite: row.bool("is_favorite"),
            fileCategories: Int(row.int("file_categories"))
        )
    }

    public static func bindings(_ item: ClipboardItem) -> [SQLiteValue] {
        func optionalInt(_ v: Int?) -> SQLiteValue { v.map { SQLiteValue.int(Int64($0)) } ?? .null }
        func optionalText(_ v: String?) -> SQLiteValue { v.map { SQLiteValue.text($0) } ?? .null }
        return [
            .text(item.id),
            .text(item.type.rawValue),
            optionalText(item.content),
            optionalText(item.title),
            optionalText(item.subtitle),
            .real(item.timestamp.timeIntervalSince1970),
            optionalText(item.sourceApp),
            optionalText(item.imagePath),
            optionalText(item.thumbnailPath),
            .int(item.isGeneratedByTool ? 1 : 0),
            .int(item.isNote ? 1 : 0),
            .int(item.isFavorite ? 1 : 0),
            optionalText(item.sourceToolAnalyticsId),
            optionalText(item.sourceToolKeyword),
            optionalText(item.textPath),
            optionalText(item.richTextPath),
            optionalInt(item.fullTextCharCount),
            optionalInt(item.fullTextLineCount),
            optionalText(item.sourceInput),
            optionalText(item.fileIconKey),
            optionalText(item.imageDimensionUnit),
            optionalText(item.payloadKey),
            .int(Int64(item.storageBytes)),
            .text(item.dedupeKey),
            optionalText(item.aliasTitle),
            .int(Int64(item.fileCategories))
        ]
    }

    /// LIKE 转义：屏蔽用户输入的通配符，保证"所见即所搜"
    /// v126（性能审计 F0660）：逐字符 `out +=` 改 Array + join（Swift String 拼接是 O(n²) 放大）
    static func escapeLike(_ text: String) -> String {
        var out = [Character]()
        out.reserveCapacity(text.count + 8)
        for ch in text {
            switch ch {
            case "\\": out.append(contentsOf: "\\\\")
            case "%":  out.append(contentsOf: "\\%")
            case "_":  out.append(contentsOf: "\\_")
            default:   out.append(ch)
            }
        }
        return String(out)
    }
}

// MARK: - 标题摘要（与读取器口径保持一致）

extension String {
    /// 首行摘要作为 title
    var firstLineBrief: String {
        let line = split(maxSplits: 1, whereSeparator: { $0 == "\n" || $0 == "\r\n" }).first.map(String.init) ?? self
        let s = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.count > 80 { return String(s.prefix(80)) + "…" }
        return s.isEmpty ? (self.isEmpty ? "" : String(self.prefix(80))) : s
    }
}
