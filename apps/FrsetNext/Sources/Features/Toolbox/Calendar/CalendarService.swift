import Foundation
import AppKit
import EventKit

// MARK: - 日历服务（EventKit + 农历 + 节假日）
// 未授权时降级：事件列表为空，并在 UI 提供"去系统设置授权"的入口。

public final class CalendarService: ObservableObject {
    public static let shared = CalendarService()

    private static let monthTitleFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy年M月"
        formatter.locale = Locale(identifier: "zh_CN")
        return formatter
    }()

    private lazy var store = EKEventStore()

    @Published public private(set) var isAuthorized = false
    /// 授权相关提示（未授权 / 被拒绝时给出中文说明）
    @Published public private(set) var authorizationHint: String?

    private init() {}

    // MARK: 授权

    public var authorizationStatus: EKAuthorizationStatus {
        EKEventStore.authorizationStatus(for: .event)
    }

    /// 启动时调用：已授权直接用；未决定则请求；被拒绝则给出提示
    public func requestAccessIfNeeded() {
        DispatchQueue.global(qos: .utility).async {
            let status = self.authorizationStatus
            DispatchQueue.main.async {
                self.update(status: status)
                if status == .notDetermined {
                    self.requestAccess()
                }
            }
        }
    }

    /// authorized 是 fullAccess 的别名；writeOnly 不允许读取日程。
    public func refreshAuthorization() {
        update(status: authorizationStatus)
    }

    /// 启动与权限引导共用同一 EventKit Store，完成后同步日历视图。
    public func requestAccess(completion: (() -> Void)? = nil) {
        let handler: EKEventStoreRequestAccessCompletionHandler = { [weak self] _, error in
            DispatchQueue.main.async {
                self?.refreshAuthorization()
                if let error { Log.warn("Calendar", "日历授权失败：\(error.localizedDescription)") }
                completion?()
            }
        }
        if #available(macOS 14.0, *) {
            store.requestFullAccessToEvents(completion: handler)
        } else {
            store.requestAccess(to: .event, completion: handler)
        }
    }


    private func update(status: EKAuthorizationStatus) {
        let authorized = status == .authorized
        let hint = authorized ? nil : "日历未获得读权限，事件列表将为空。可在「系统设置 → 隐私与安全性 → 日历」中开启完整访问。"
        guard isAuthorized != authorized || authorizationHint != hint else { return }
        isAuthorized = authorized
        authorizationHint = hint
        if !authorized, let hint { Log.warn("Calendar", hint) }
    }

    // MARK: 事件读取

    public func events(from start: Date, to end: Date) -> [CalendarEvent] {
        guard isAuthorized else { return [] }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        let ekEvents = store.events(matching: predicate)
        return ekEvents.map { e in
            CalendarEvent(id: e.eventIdentifier ?? e.calendarItemIdentifier,
                          title: e.title ?? "(无标题)",
                          startDate: e.startDate,
                          endDate: e.endDate,
                          isAllDay: e.isAllDay)
        }.sorted { $0.startDate < $1.startDate }
    }

    // MARK: 月视图数据

    public static func calendar(firstWeekday: Int) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "zh_CN")
        calendar.firstWeekday = firstWeekday
        calendar.timeZone = .current
        return calendar
    }

    /// 生成覆盖 base 到 through 的月网格；未提供 through 时返回单个 42 天网格。
    public func monthDays(for base: Date, through end: Date? = nil,
                          firstWeekday: Int? = nil,
                          previewEvents: [CalendarEvent]? = nil,
                          showLunar: Bool? = nil,
                          today: Date = Date()) -> [CalendarDay] {
        let calendar = Self.calendar(firstWeekday: firstWeekday ?? Preferences.shared.calendarFirstWeekday)

        let comps = calendar.dateComponents([.year, .month], from: base)
        guard let firstOfMonth = calendar.date(from: comps) else { return [] }

        let offset = (calendar.component(.weekday, from: firstOfMonth) - calendar.firstWeekday + 7) % 7
        guard let gridStart = calendar.date(byAdding: .day, value: -offset, to: firstOfMonth) else { return [] }

        let showLunar = showLunar ?? Preferences.shared.calendarShowLunar
        guard let firstGridEnd = calendar.date(byAdding: .day, value: 42, to: gridStart) else { return [] }
        let finalGridStart: Date
        if let end, end >= firstGridEnd {
            guard let endMonthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: end)) else {
                return []
            }
            let endOffset = (calendar.component(.weekday, from: endMonthStart) - calendar.firstWeekday + 7) % 7
            guard let endGridStart = calendar.date(byAdding: .day, value: -endOffset, to: endMonthStart) else {
                return []
            }
            finalGridStart = endGridStart
        } else {
            finalGridStart = gridStart
        }
        // 一次读取首尾网格的连续区间，避免查询及计算重叠日期两次。
        guard let gridEnd = calendar.date(byAdding: .day, value: 42, to: finalGridStart),
              let dayCount = calendar.dateComponents([.day], from: gridStart, to: gridEnd).day else {
            return []
        }
        var eventsByDay: [Date: [CalendarEvent]] = [:]
        for event in previewEvents ?? events(from: gridStart, to: gridEnd) {
            eventsByDay[calendar.startOfDay(for: event.startDate), default: []].append(event)
        }

        var days: [CalendarDay] = []
        for index in 0..<dayCount {
            guard let date = calendar.date(byAdding: .day, value: index, to: gridStart) else { continue }
            let weekday = calendar.component(.weekday, from: date)

            var lunarText: String?
            // v126（性能审计 F1354）：holiday(on:) 每格只算一次——原实现 lunarText 分支
            // 与 holidayText 字段各调一次（42 格 × 2 = 84 次查表 + Calendar 分量换算）。
            // 这里同时缓存 dayCell 原本每次渲染都会重复计算的节日/节气状态。
            let holidayName = HolidayManager.holiday(on: date)
            var isFestival: Bool?
            if showLunar {
                let lunar = LunarCalendar.lunarDate(date)
                let lunarFestival = lunar.flatMap { LunarCalendar.lunarFestival($0) }
                let solarTerm = LunarCalendar.solarTerm(date)
                isFestival = holidayName != nil || lunarFestival != nil || solarTerm != nil
                // 保持原 dayCell 的显示优先级：农历节日 → 节气 → 法定假日 → 农历日名。
                if let festival = lunarFestival {
                    lunarText = festival
                } else if lunar != nil, let term = solarTerm {
                    lunarText = term
                } else if let holiday = holidayName {
                    lunarText = holiday
                } else if let lunar {
                    lunarText = lunar.day == 1
                        ? (lunar.isLeapMonth ? "闰\(lunar.monthName)" : lunar.monthName)
                        : lunar.dayName
                } else {
                    lunarText = HolidayManager.festival(on: date)
                }
            }

            let day = CalendarDay(date: date,
                                  isToday: calendar.isDate(date, inSameDayAs: today),
                                  isWeekend: weekday == 1 || weekday == 7,
                                  lunarText: lunarText,
                                  holidayText: holidayName,
                                  isFestival: isFestival,
                                  events: eventsByDay[calendar.startOfDay(for: date)] ?? [])
            days.append(day)
        }
        return days
    }

    /// 月份标题："2026年10月"
    public static func monthTitle(_ date: Date) -> String {
        monthTitleFormatter.string(from: date)
    }
}
