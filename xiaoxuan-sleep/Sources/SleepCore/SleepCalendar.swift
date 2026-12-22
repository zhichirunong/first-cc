import Foundation

public enum SleepDayConfig {
    /// 睡眠日从中午 12:00 开始：这样「前一天的午睡 + 当晚的整夜睡眠」属于同一个睡眠日，
    /// 跨午夜的夜间睡眠不会被拆成两天。
    public static let boundaryHour = 12
}

/// 一个「睡眠日」窗口，默认是某天 12:00 到次日 12:00。
public struct SleepDayWindow: Equatable, Hashable, Sendable {
    public let start: Date
    public let end: Date

    public init(start: Date, end: Date) {
        self.start = start
        self.end = end
    }

    public var duration: TimeInterval {
        end.timeIntervalSince(start)
    }

    public func contains(_ date: Date) -> Bool {
        date >= start && date < end
    }

    /// 该窗口是否包含指定时刻（默认现在），也就是是否为「当前睡眠日」。
    public func isCurrent(now: Date = Date()) -> Bool {
        contains(now)
    }

    /// 把时间映射到窗口内的 0...1 位置。
    public func fraction(of date: Date) -> Double {
        guard duration > 0 else { return 0 }
        return min(max(date.timeIntervalSince(start) / duration, 0), 1)
    }

    public func date(atFraction fraction: Double) -> Date {
        start.addingTimeInterval(min(max(fraction, 0), 1) * duration)
    }

    public func clamped(_ date: Date) -> Date {
        if date < start { return start }
        if date > end { return end }
        return date
    }
}

public enum SleepCalendar {
    /// 包含指定时刻的睡眠日窗口。
    public static func window(
        containing date: Date,
        calendar: Calendar = .current,
        boundaryHour: Int = SleepDayConfig.boundaryHour
    ) -> SleepDayWindow {
        let dayStart = calendar.startOfDay(for: date)
        let todayBoundary = boundaryStart(forDayOf: dayStart, calendar: calendar, boundaryHour: boundaryHour)
        if date >= todayBoundary {
            return makeWindow(start: todayBoundary, calendar: calendar)
        }
        let previousDay = calendar.date(byAdding: .day, value: -1, to: dayStart) ?? dayStart
        let previousBoundary = boundaryStart(forDayOf: previousDay, calendar: calendar, boundaryHour: boundaryHour)
        return makeWindow(start: previousBoundary, calendar: calendar)
    }

    /// 为某一天的 0 点日期生成睡眠日窗口。
    public static func window(
        forDayOf dayStart: Date,
        calendar: Calendar = .current,
        boundaryHour: Int = SleepDayConfig.boundaryHour
    ) -> SleepDayWindow {
        let start = boundaryStart(forDayOf: calendar.startOfDay(for: dayStart), calendar: calendar, boundaryHour: boundaryHour)
        return makeWindow(start: start, calendar: calendar)
    }

    /// 所有需要展示的睡眠日：录像涉及的、有标注的，以及当前所在的睡眠日。按时间倒序。
    public static func allWindows(
        clips: [ClipInfo],
        episodes: [SleepEpisode],
        now: Date = Date(),
        calendar: Calendar = .current,
        boundaryHour: Int = SleepDayConfig.boundaryHour
    ) -> [SleepDayWindow] {
        var starts = Set<Date>()
        starts.insert(window(containing: now, calendar: calendar, boundaryHour: boundaryHour).start)
        for clip in clips {
            starts.insert(window(containing: clip.start, calendar: calendar, boundaryHour: boundaryHour).start)
            if clip.duration > 0 {
                let lastMoment = clip.end.addingTimeInterval(-0.001)
                starts.insert(window(containing: lastMoment, calendar: calendar, boundaryHour: boundaryHour).start)
            }
        }
        for episode in episodes {
            starts.insert(window(containing: episode.start, calendar: calendar, boundaryHour: boundaryHour).start)
        }
        return starts.sorted(by: >).map {
            let end = calendar.date(byAdding: .day, value: 1, to: $0) ?? $0.addingTimeInterval(86_400)
            return SleepDayWindow(start: $0, end: end)
        }
    }

    // MARK: - 内部

    private static func boundaryStart(forDayOf dayStart: Date, calendar: Calendar, boundaryHour: Int) -> Date {
        if let boundary = calendar.date(bySettingHour: boundaryHour, minute: 0, second: 0, of: dayStart) {
            return boundary
        }
        return calendar.date(byAdding: .hour, value: boundaryHour, to: dayStart) ?? dayStart
    }

    private static func makeWindow(start: Date, calendar: Calendar) -> SleepDayWindow {
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        return SleepDayWindow(start: start, end: end)
    }
}
