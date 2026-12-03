import SwiftUI
import AppKit

// MARK: - 主面板「日历」卡（原版两周视图，1:1）
//
// 原版实测（400×700 面板）：白底圆角卡，高约 112pt。
//   ‹ 2026年10月 ›                                    ⌄
//   周日   周一   周二   周三   周四   周五   周六
//    11    12    13    14    15    16   [17]
//   初二   初三   初四   初五   初六   初七   初八
//    18    19    20    21    22    23    24
//   重阳   初十   十一   十二   十三   霜降   十五
//
// 交互：‹ › 前后翻两周；点月标题回今天；⌄ 折叠（只留标题行）。
// 今天 = 蓝底白字圆角块；节气/节日 = 橙色文字。

public struct CalendarSectionView: View {
    @Environment(\.settingsPreviewPersonalization) private var previewPersonalization
    @Environment(\.isSettingsPreview) private var isSettingsPreview
    private var accent: Color { (previewPersonalization ?? .shared).accentColor ?? .accentColor }
    @ObservedObject private var service = CalendarService.shared
    @AppStorage(Preferences.Keys.calendarFirstWeekday) private var savedFirstWeekday = 1
    @AppStorage(Preferences.Keys.calendarShowLunar) private var savedShowLunar = true
    private let previewFirstWeekday: Int?
    private let previewShowLunar: Bool?
    private let previewDate: Date?
    private let previewEvents: [CalendarEvent]?
    private let previewSelectedDate: Date?
    private var firstWeekday: Int { previewFirstWeekday ?? savedFirstWeekday }
    private var showLunar: Bool { previewShowLunar ?? savedShowLunar }
    private var calendar: Calendar { CalendarService.calendar(firstWeekday: firstWeekday) }
    /// 当前两周期间的锚点（渲染时归一化到所选周起始日）
    @Stored private var anchor: Date = Date()
    @Stored private var collapsed = false
    /// 缓存 42 天数据（含农历/节气/事件），避免每帧查 EventKit
    @Stored private var cachedDays: [CalendarDay] = []
    /// 横滑只由展开且悬停中的日历卡消费。
    @Stored private var isHovered = false
    /// 横向滚动累积量（两指左右滑切周）
    ///
    /// 2026-11-26 修复（二轮 low）：原来是 @Stored（StoredBox 的 @Published），每个
    /// scrollWheel 事件（|dx|>0.3 就写一次）都会发布 objectWillChange → 整个面板区段重算，
    /// 而它只有跨 12pt 阈值时才有语义。改为普通静态量，只在主线程的 local monitor /
    /// onHover 里读写，不参与渲染、不触发视图更新。
    private static var scrollAccum: CGFloat = 0
    /// 滚动监听 token（窗口内 local monitor）
    @Stored private var scrollMonitor: Any? = nil
    @Stored private var scrollHostView = NSView()
    /// 点选的日期（v132：此前日期点击只发通知无任何视觉反馈，观感即"点不动"）
    @Stored private var selectedDay: Date? = nil
    @Environment(\.colorScheme) private var colorScheme

    private static let weekdayTitles = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]

    public init(firstWeekday: Int? = nil, previewDate: Date? = nil,
                previewEvents: [CalendarEvent]? = nil, previewSelectedDate: Date? = nil,
                showLunar: Bool? = nil) {
        previewFirstWeekday = firstWeekday
        previewShowLunar = showLunar
        self.previewDate = previewDate
        self.previewEvents = previewEvents
        self.previewSelectedDate = previewSelectedDate
        _anchor = Stored(wrappedValue: previewDate ?? Date())
        _selectedDay = Stored(wrappedValue: previewSelectedDate)
    }

    public var body: some View {
        VStack(spacing: 6) {
            header
            if !collapsed {
                weekdayHeader
                weeksGrid
                // v111：未授权时 surfaced 提示（CalendarService.authorizationHint 此前无 UI 消费）
                if !isSettingsPreview && !service.isAuthorized {
                    calendarPermissionBanner
                }
            }
        }
        // v91（2026-10-20 用户：「日历与剪贴板没有统一宽度」）：
        // 外层强制满宽（与剪贴板行卡同宽）；内边距 14→10 与行内 10pt 对齐，
        // 卡片左右边缘与内容起始线同源。
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        // v111：同走 WhiteGlassCard（三级玻璃 L2 内容卡层，与剪贴板行卡同族）
        .whiteGlassCard(Theme.Radius.card)
        .background(CalendarWindowAnchor(view: scrollHostView).allowsHitTesting(false))
        .onHover { hovering in
            isHovered = hovering
            if !hovering { Self.scrollAccum = 0 }
        }
        .onAppear {
            reload()
            if !isSettingsPreview { installScrollMonitor() }
        }
        .onChange(of: firstWeekday) { _ in reload() }
        .onChange(of: showLunar) { _ in cachedDays = []; reload() }
        .onChange(of: service.isAuthorized) { _ in
            if !isSettingsPreview { cachedDays = []; reload() }
        }
        .onDisappear { removeScrollMonitor() }
    }

    // v126（性能审计 死代码复审）：删除死计算属性 cardFill（零引用，非框架回调）

    /// 日历未授权提示条（v111）：日期仍可见，事件/节假日为空；「去授权」弹统一权限引导窗
    private var calendarPermissionBanner: some View {
        HStack(spacing: 6) {
            Image(systemName: "calendar.badge.exclamationmark")
                .font(.system(size: 11))
                .foregroundStyle(.orange)
            Text("日历未授权，仅显示日期")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer()
            Button("去授权") { PermissionGuideWindowController.shared.show() }
                .buttonStyle(.borderless)
                .font(.system(size: 11))
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
    }

    // MARK: 标题行

    private var header: some View {
        HStack(spacing: 8) {
            Button {
                shift(-7)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandCursor()
            .help("上一周")

            Button {
                anchor = previewDate ?? Date()
                reload()
            } label: {
                Text(monthTitle)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(minWidth: 92, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandCursor()
            .help("回到今天")

            Button { shift(7) } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandCursor()
            .help("下一周")

            Spacer(minLength: 4)

            Button {
                // v155.1：展开/收起统一 fast（此前这里是 spring，投屏页是 easeOut，
                // 同一个「点箭头展开」动作两种手感）。chevron 的 90° 旋转与高度变化同一条曲线。
                withAnimation(Theme.Motion.fast) {
                    collapsed.toggle()
                }
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(collapsed ? -90 : 0))
                    .frame(width: 20, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandCursor()
            .help(collapsed ? "展开日历" : "收起日历")
        }
    }

    private var weekdayHeader: some View {
        HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { index in
                let title = Self.weekdayTitles[(index + firstWeekday - 1) % 7]
                Text(title)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiaryText)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.top, 1)
    }

    // MARK: 两行日期

    private var weeksGrid: some View {
        let days = twoWeekDays
        return VStack(spacing: 1) {
            ForEach(0..<2, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { column in
                        dayCell(row: row, column: column, days: days)
                    }
                }
            }
        }
    }

    private func dayCell(row: Int, column: Int, days: [CalendarDay]) -> some View {
        let index = row * 7 + column
        let day = index < days.count ? days[index] : nil
        let isToday = day?.isToday ?? false
        let hasHoliday = day?.holidayText?.isEmpty == false
        let isFestival: Bool
        if let cached = day?.isFestival {
            isFestival = cached
        } else {
            let solarTerm = showLunar || !hasHoliday
                ? day.flatMap { LunarCalendar.solarTerm($0.date) }
                : nil
            let lunar = showLunar || (!hasHoliday && solarTerm == nil)
                ? day.flatMap { LunarCalendar.lunarDate($0.date) }
                : nil
            isFestival = hasHoliday || solarTerm != nil
                || lunar.flatMap { LunarCalendar.lunarFestival($0) } != nil
        }
        let lunarDisplay = showLunar ? day?.lunarDisplay() : nil
        // v132：点选态（今天有蓝底胶囊，其余选中日用描边环）
        let isSelected: Bool = {
            guard let date = day?.date, let selected = selectedDay else { return false }
            return Calendar.current.isDate(date, inSameDayAs: selected)
        }()

        return VStack(spacing: 0) {
            Text(day.map { "\(Calendar.current.component(.day, from: $0.date))" } ?? "")
                .font(.system(size: 14, weight: isToday ? .semibold : .regular))
                .foregroundStyle(isToday ? Color.white : Color.primary)
                .frame(height: 18)
            Text(showLunar ? (lunarDisplay ?? " ") : " ")
                .font(.system(size: 11))
                .foregroundStyle(isToday ? Color.white.opacity(0.92)
                                         : (isFestival ? Color.orange : Color.secondary))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(height: 12)
            Circle()
                .fill(day?.events.isEmpty == false ? accent : .clear)
                .frame(width: 3, height: 3)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 34)
        .background {
            if isToday {
                // 今天：胶囊底固定 30×30，居中——不再按列宽撑满（旧版块面过大）
                RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                    .fill(accent)
                    .frame(width: 32, height: 32)
            } else if isSelected {
                // 选中日：描边环（与今天胶囊同心，点击的即时反馈）
                RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                    .strokeBorder(accent.opacity(0.55), lineWidth: 1.5)
                    .frame(width: 32, height: 32)
            }
        }
        .contentShape(Rectangle())
        .pointingHandCursor()
        .onTapGesture {
            guard let date = day?.date else { return }
            selectedDay = date
            if !isSettingsPreview {
                NotificationCenter.default.post(name: .calendarDidSelectDay, object: nil,
                                                userInfo: ["date": date])
            }
        }
    }

    // MARK: 两指左右滑动切周（trackpad 横向滚动）

    /// 窗口内 local monitor：命中区限定在日历卡内、且以横向滚动为主才处理。
    /// 与箭头语义一致：向右滑（内容右移）看更早一周，向左滑看后一周。
    private func installScrollMonitor() {
        guard scrollMonitor == nil else { return }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            guard !collapsed, isHovered, let win = event.window,
                  win === activeWindow else { return event }
            let dx = event.scrollingDeltaX
            let dy = event.scrollingDeltaY
            guard abs(dx) > abs(dy), abs(dx) > 0.3 else { return event }
            Self.scrollAccum += dx
            if abs(Self.scrollAccum) >= 12 {
                shift(Self.scrollAccum > 0 ? -7 : 7)
                Self.scrollAccum = 0
            }
            return nil
        }
    }

    private func removeScrollMonitor() {
        if let monitor = scrollMonitor { NSEvent.removeMonitor(monitor) }
        scrollMonitor = nil
        Self.scrollAccum = 0
    }

    /// 日历卡实际所在窗口（主面板或独立悬浮窗）。
    private var activeWindow: NSWindow? {
        scrollHostView.window
    }

    // MARK: 数据

    /// 两周 14 天（按当前锚点所在周起算）
    private var twoWeekDays: [CalendarDay] {
        let start = calendar.dateInterval(of: .weekOfYear, for: anchor)?.start ?? anchor
        var map: [Date: CalendarDay] = [:]
        for day in cachedDays { map[calendar.startOfDay(for: day.date)] = day }
        return (0..<14).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
            if let hit = map[calendar.startOfDay(for: date)] { return hit }
            return CalendarDay(date: date,
                               isToday: calendar.isDateInToday(date),
                               isWeekend: calendar.component(.weekday, from: date) == 1
                                       || calendar.component(.weekday, from: date) == 7)
        }
    }

    private var monthTitle: String {
        let start = calendar.dateInterval(of: .weekOfYear, for: anchor)?.start ?? anchor
        return CalendarService.monthTitle(start)
    }

    private func shift(_ days: Int) {
        guard let next = calendar.date(byAdding: .day, value: days, to: anchor) else { return }
        anchor = next
        reload()
    }

    private func reload() {
        let start = calendar.dateInterval(of: .weekOfYear, for: anchor)?.start ?? anchor
        guard let end = calendar.date(byAdding: .day, value: 13, to: start) else { return }
        // 周起始或导航变化仍复用已取的事件；只有显示范围超出缓存才读 EventKit。
        if cachedDays.contains(where: { calendar.isDate($0.date, inSameDayAs: start) }),
           cachedDays.contains(where: { calendar.isDate($0.date, inSameDayAs: end) }) { return }
        let sampleEvents = isSettingsPreview ? (previewEvents ?? []) : nil
        let today = previewDate ?? Date()
        cachedDays = service.monthDays(for: start, through: end, firstWeekday: firstWeekday,
                                       previewEvents: sampleEvents, showLunar: showLunar, today: today)
    }
}

private struct CalendarWindowAnchor: NSViewRepresentable {
    let view: NSView

    func makeNSView(context: Context) -> NSView { view }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

// MARK: - 农历展示

private extension CalendarDay {
    /// 单元格第二行：优先节气/节日名，其次农历日名
    /// 原版日历第二行文字更短：「重阳节」→「重阳」、「国庆节」→「国庆」
    static func shortName(_ text: String) -> String {
        text.hasSuffix("节") && text.count > 2 ? String(text.dropLast()) : text
    }

    func lunarDisplay() -> String {
        if let text = lunarText, !text.isEmpty { return Self.shortName(text) }
        if let holiday = holidayText, !holiday.isEmpty { return Self.shortName(holiday) }
        return ""
    }
}

public extension Notification.Name {
    /// 点击日历某一天（userInfo["date"]）
    static let calendarDidSelectDay = Notification.Name("frset.calendar.didSelectDay")
}
