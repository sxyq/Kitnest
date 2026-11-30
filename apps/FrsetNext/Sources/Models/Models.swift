import Foundation
import UniformTypeIdentifiers

// MARK: - 剪贴板（05 号规格，字段与 clipboard.sqlite 一一对应）

public enum ClipboardItemType: String, Codable, CaseIterable, Sendable {
    case text, richtext, image, file, url
}

public enum ClipboardFileCategories {
    public static let pdf = 1
    public static let audio = 2
    public static let video = 4
    public static let media = audio | video

    public static func classify(_ paths: String) -> Int {
        paths.split(separator: "\n").reduce(0) { flags, path in
            let ext = (String(path) as NSString).pathExtension.lowercased()
            guard let type = UTType(filenameExtension: ext) else { return flags }
            var result = flags
            if type.conforms(to: .pdf) { result |= pdf }
            if type.conforms(to: .audio) { result |= audio }
            if type.conforms(to: .movie) || type.conforms(to: .video) { result |= video }
            return result
        }
    }
}

public struct ClipboardItem: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let type: ClipboardItemType
    public var content: String?
    public var title: String?
    public var subtitle: String?
    public let timestamp: Date
    public let sourceApp: String?
    public let imagePath: String?
    public let thumbnailPath: String?
    public let isGeneratedByTool: Bool
    public var isNote: Bool
    public let sourceToolAnalyticsId: String?
    public let sourceToolKeyword: String?
    public let textPath: String?
    public let richTextPath: String?
    public let fullTextCharCount: Int?
    public let fullTextLineCount: Int?
    public let sourceInput: String?
    public let fileIconKey: String?
    public let imageDimensionUnit: String?
    public let payloadKey: String?
    public var storageBytes: Int
    public let dedupeKey: String
    public var aliasTitle: String?
    public var tagIDs: [String]
    public let fileCategories: Int
    private var favoriteFlag: Bool? = nil
    public var isFavorite: Bool {
        get { favoriteFlag ?? false }
        set { favoriteFlag = newValue }
    }

    public init(id: String = UUID().uuidString,
                type: ClipboardItemType,
                content: String? = nil,
                title: String? = nil,
                subtitle: String? = nil,
                timestamp: Date = Date(),
                sourceApp: String? = nil,
                imagePath: String? = nil,
                thumbnailPath: String? = nil,
                isGeneratedByTool: Bool = false,
                isNote: Bool = false,
                sourceToolAnalyticsId: String? = nil,
                sourceToolKeyword: String? = nil,
                textPath: String? = nil,
                richTextPath: String? = nil,
                fullTextCharCount: Int? = nil,
                fullTextLineCount: Int? = nil,
                sourceInput: String? = nil,
                fileIconKey: String? = nil,
                imageDimensionUnit: String? = nil,
                payloadKey: String? = nil,
                storageBytes: Int = 0,
                dedupeKey: String,
                aliasTitle: String? = nil,
                tagIDs: [String] = [],
                isFavorite: Bool = false,
                fileCategories: Int? = nil) {
        self.id = id; self.type = type; self.content = content; self.title = title
        self.subtitle = subtitle; self.timestamp = timestamp; self.sourceApp = sourceApp
        self.imagePath = imagePath; self.thumbnailPath = thumbnailPath
        self.isGeneratedByTool = isGeneratedByTool; self.isNote = isNote
        self.sourceToolAnalyticsId = sourceToolAnalyticsId; self.sourceToolKeyword = sourceToolKeyword
        self.textPath = textPath; self.richTextPath = richTextPath
        self.fullTextCharCount = fullTextCharCount; self.fullTextLineCount = fullTextLineCount
        self.sourceInput = sourceInput; self.fileIconKey = fileIconKey
        self.imageDimensionUnit = imageDimensionUnit; self.payloadKey = payloadKey
        self.storageBytes = storageBytes; self.dedupeKey = dedupeKey
        self.aliasTitle = aliasTitle; self.tagIDs = tagIDs
        self.favoriteFlag = isFavorite
        self.fileCategories = fileCategories ?? (type == .file ? ClipboardFileCategories.classify(content ?? "") : 0)
    }

    /// 去重键：类型前缀 + 内容指纹（05 §5.2）
    public static func makeDedupeKey(type: ClipboardItemType, content: String?, imageHash: String?) -> String {
        switch type {
        case .image:  return "img:" + (imageHash ?? UUID().uuidString)
        case .file:   return "file:" + (content ?? "").sha256
        default:      return "txt:" + (content ?? "").sha256
        }
    }

    /// v260（滚动掉帧）：结果按「内容指纹 + 条目 id」缓存。
    ///
    /// `truncatedForDisplay` 会对**整段内容**做一次全量字符串替换，
    /// 长文本（几千字符的代码/日志）时每行每帧一遍，滚动直接掉帧。
    /// dedupeKey 是内容指纹，内容一改 key 就变，不会拿到过期标题；
    /// aliasTitle / title 非空时走上面的分支，根本不进缓存。
    private static let displayTitleCache: NSCache<NSString, NSString> = {
        let c = NSCache<NSString, NSString>()
        c.countLimit = 512
        return c
    }()

    public var displayTitle: String {
        if let a = aliasTitle, !a.isEmpty { return a }
        if let t = title, !t.isEmpty { return t }
        let key = (dedupeKey + "|" + id) as NSString
        if let hit = Self.displayTitleCache.object(forKey: key) { return hit as String }
        let value = (content ?? "").truncatedForDisplay
        Self.displayTitleCache.setObject(value as NSString, forKey: key)
        return value
    }
}

public struct Tag: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public var name: String
    public var colorHex: String
    public let createdAt: Date
    public var updatedAt: Date
    /// v286（2026-11-23 剪贴板三栏）：标签分组与组内排序。
    /// 旧数据解码缺字段时为 nil/0，不破坏既有标签。
    public var groupID: String?
    public var sortOrder: Int

    public init(id: String = UUID().uuidString, name: String, colorHex: String = "#8E8E93",
                createdAt: Date = Date(), updatedAt: Date = Date(),
                groupID: String? = nil, sortOrder: Int = 0) {
        self.id = id; self.name = name; self.colorHex = colorHex
        self.createdAt = createdAt; self.updatedAt = updatedAt
        self.groupID = groupID; self.sortOrder = sortOrder
    }
}

/// v286：标签分组（用户自定义分组：名称/颜色/排序）。
/// 删除分组只解绑标签（tags.group_id → NULL），不删任何剪贴板记录。
public struct TagGroup: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public var name: String
    public var colorHex: String
    public var sortOrder: Int
    public let createdAt: Date
    public var updatedAt: Date

    public init(id: String = UUID().uuidString, name: String, colorHex: String = "#8E8E93",
                sortOrder: Int = 0, createdAt: Date = Date(), updatedAt: Date = Date()) {
        self.id = id; self.name = name; self.colorHex = colorHex
        self.sortOrder = sortOrder; self.createdAt = createdAt; self.updatedAt = updatedAt
    }
}

/// v286：收藏等级（0 未收藏 / 1 普通 / 2 重要 / 3 置顶）。
public enum FavoriteLevel: Int, Codable, CaseIterable, Sendable {
    case none = 0, normal = 1, important = 2, pinned = 3

    public var title: String {
        switch self {
        case .none: return "未收藏"
        case .normal: return "普通收藏"
        case .important: return "重要收藏"
        case .pinned: return "置顶收藏"
        }
    }
    public var symbolName: String {
        switch self {
        case .none: return "star"
        case .normal: return "star.fill"
        case .important: return "exclamationmark.circle.fill"
        case .pinned: return "pin.fill"
        }
    }
}

// MARK: - 工具箱（10 号规格）

public enum ToolKind: String, Codable, CaseIterable, Sendable {
    case timestampConverter, ipAddress, varNameConverter, base64, urlEncode
    case jsonFormat, codePreview, imageCompress, colorPicker, translation, hashGenerator
    case uuid, summary, polish, qrCode
}

public struct ToolInvocationRecord: Codable, Identifiable, Sendable {
    public let id: String
    public let kind: ToolKind
    public let input: String
    public let output: String
    public let createdAt: Date
    public init(id: String = UUID().uuidString, kind: ToolKind, input: String, output: String, createdAt: Date = Date()) {
        self.id = id; self.kind = kind; self.input = input; self.output = output; self.createdAt = createdAt
    }
}

// MARK: - AI（09 号规格）

public enum LLMProviderKind: String, Codable, CaseIterable, Sendable {
    case anthropic, gemini, openAICompatible, ollama
}

public struct LLMMessage: Codable, Identifiable, Hashable, Sendable {
    public enum Role: String, Codable, Sendable { case system, user, assistant }
    public let id: String
    public var role: Role
    public var content: String
    public init(id: String = UUID().uuidString, role: Role, content: String) {
        self.id = id; self.role = role; self.content = content
    }
}

public struct LLMChatSession: Codable, Identifiable, Sendable {
    public let id: String
    public var title: String
    public var messages: [LLMMessage]
    public var provider: LLMProviderKind
    public var model: String?
    public let createdAt: Date
    public var updatedAt: Date
    public init(id: String = UUID().uuidString, title: String = "新会话", messages: [LLMMessage] = [],
                provider: LLMProviderKind = .anthropic, model: String? = nil,
                createdAt: Date = Date(), updatedAt: Date = Date()) {
        self.id = id; self.title = title; self.messages = messages
        self.provider = provider; self.model = model
        self.createdAt = createdAt; self.updatedAt = updatedAt
    }
}

// MARK: - 监测（03 号规格）

public struct MonitorSample: Sendable {
    public var cpuUsage: Double          // 0..1
    public var systemCPU: Double
    public var userCPU: Double
    public var idleCPU: Double
    public var perCore: [Double]
    public var memoryUsed: UInt64
    public var memoryTotal: UInt64
    public var memoryPressure: Double    // 0..1
    public var swapUsed: UInt64
    public var diskRead: UInt64          // bytes/s
    public var diskWrite: UInt64
    public var netUpload: UInt64         // bytes/s
    public var netDownload: UInt64
    public var temperatures: [String: Double]
    public var batteryLevel: Double?
    // MARK: 整机与芯片功耗（SMC / IOReport，共用秒级采样）
    /// 功率绝对值（W）；nil = 读不到
    public var powerWatts: Double?
    public var cpuPowerWatts: Double?
    public var gpuPowerWatts: Double?
    public var anePowerWatts: Double?
    public var ramPowerWatts: Double?
    public var dcsPowerWatts: Double?
    public var chipPowerWatts: Double?
    public var inputPowerWatts: Double?
    /// 整机负载为输出侧；输入功率独立存入 inputPowerWatts。
    public var powerIsInput: Bool
    /// 是否正在充电（接电且 BatteryPower > 0）
    public var isCharging: Bool
    /// 是否接着外部电源
    public var externalPower: Bool
    public init() {
        cpuUsage = 0; systemCPU = 0; userCPU = 0; idleCPU = 1; perCore = []
        memoryUsed = 0; memoryTotal = 0; memoryPressure = 0; swapUsed = 0
        diskRead = 0; diskWrite = 0; netUpload = 0; netDownload = 0
        temperatures = [:]; batteryLevel = nil
        powerWatts = nil; powerIsInput = false; isCharging = false; externalPower = false
    }
}

// MARK: - 日历（10 号规格 B）

public struct CalendarDay: Identifiable, Hashable, Sendable {
    public let id: String
    public var date: Date
    public var isToday: Bool
    public var isWeekend: Bool
    public var lunarText: String?
    public var holidayText: String?
    /// 月份已计算节庆状态时缓存；nil 表示由日期单元格按需计算。
    public var isFestival: Bool?
    public var events: [CalendarEvent]
    // v126（性能审计 F1781）：DateFormatter 复用——CalendarDay.init 是日历网格每格都要
    // 走一次的构造（一屏 42 格 × 每次渲染），原实现每次 new 一个 DateFormatter。
    // 提为 static 缓存（NSDateFormatter 读取线程安全）。
    private static let idFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyyMMdd"
        return fmt
    }()

    public init(date: Date, isToday: Bool = false, isWeekend: Bool = false,
                lunarText: String? = nil, holidayText: String? = nil,
                isFestival: Bool? = nil, events: [CalendarEvent] = []) {
        self.id = Self.idFormatter.string(from: date)
        self.date = date; self.isToday = isToday; self.isWeekend = isWeekend
        self.lunarText = lunarText; self.holidayText = holidayText
        self.isFestival = isFestival; self.events = events
    }
}

public struct CalendarEvent: Identifiable, Hashable, Sendable {
    public let id: String
    public var title: String
    public var startDate: Date
    public var endDate: Date?
    public var isAllDay: Bool
    public init(id: String = UUID().uuidString, title: String, startDate: Date,
                endDate: Date? = nil, isAllDay: Bool = false) {
        self.id = id; self.title = title; self.startDate = startDate
        self.endDate = endDate; self.isAllDay = isAllDay
    }
}
