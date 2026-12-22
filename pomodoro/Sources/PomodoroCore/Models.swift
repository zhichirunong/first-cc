import Foundation

/// 番茄钟的三个阶段。
public enum Phase: String, Codable, CaseIterable, Sendable {
    case focus
    case shortBreak
    case longBreak
}

/// 用户可配置的全部计时偏好。
public struct PomodoroSettings: Codable, Equatable, Sendable {
    public static let focusMinutesRange = 1...120
    public static let shortBreakMinutesRange = 1...30
    public static let longBreakMinutesRange = 1...60
    public static let longBreakIntervalRange = 2...8

    public var focusMinutes: Int
    public var shortBreakMinutes: Int
    public var longBreakMinutes: Int
    public var longBreakInterval: Int
    public var autoStartBreaks: Bool
    public var autoStartFocus: Bool
    public var soundEnabled: Bool
    public var notificationsEnabled: Bool

    public init(
        focusMinutes: Int = 25,
        shortBreakMinutes: Int = 5,
        longBreakMinutes: Int = 15,
        longBreakInterval: Int = 4,
        autoStartBreaks: Bool = true,
        autoStartFocus: Bool = false,
        soundEnabled: Bool = true,
        notificationsEnabled: Bool = true
    ) {
        self.focusMinutes = focusMinutes
        self.shortBreakMinutes = shortBreakMinutes
        self.longBreakMinutes = longBreakMinutes
        self.longBreakInterval = longBreakInterval
        self.autoStartBreaks = autoStartBreaks
        self.autoStartFocus = autoStartFocus
        self.soundEnabled = soundEnabled
        self.notificationsEnabled = notificationsEnabled
    }

    /// 把数值限制在合法范围内，避免异常配置导致计时器行为失常。
    public func clamped() -> PomodoroSettings {
        var copy = self
        copy.focusMinutes = Self.clamp(focusMinutes, to: Self.focusMinutesRange)
        copy.shortBreakMinutes = Self.clamp(shortBreakMinutes, to: Self.shortBreakMinutesRange)
        copy.longBreakMinutes = Self.clamp(longBreakMinutes, to: Self.longBreakMinutesRange)
        copy.longBreakInterval = Self.clamp(longBreakInterval, to: Self.longBreakIntervalRange)
        return copy
    }

    public func duration(for phase: Phase) -> TimeInterval {
        switch phase {
        case .focus:
            return TimeInterval(focusMinutes * 60)
        case .shortBreak:
            return TimeInterval(shortBreakMinutes * 60)
        case .longBreak:
            return TimeInterval(longBreakMinutes * 60)
        }
    }

    private static func clamp(_ value: Int, to range: ClosedRange<Int>) -> Int {
        min(max(value, range.lowerBound), range.upperBound)
    }
}

/// 某一天完成的番茄数与专注分钟数。
public struct DayRecord: Codable, Equatable, Sendable {
    public var sessions: Int
    public var focusMinutes: Int

    public init(sessions: Int = 0, focusMinutes: Int = 0) {
        self.sessions = sessions
        self.focusMinutes = focusMinutes
    }
}

/// 一个阶段结束时发出的事件，界面和通知服务据此提醒用户。
public struct SessionCompletion: Equatable, Sendable {
    public let finished: Phase
    public let next: Phase
    public let autoStarted: Bool
    public let todaySessions: Int
    public let completedInCycle: Int
    public let longBreakInterval: Int

    public init(
        finished: Phase,
        next: Phase,
        autoStarted: Bool,
        todaySessions: Int,
        completedInCycle: Int,
        longBreakInterval: Int
    ) {
        self.finished = finished
        self.next = next
        self.autoStarted = autoStarted
        self.todaySessions = todaySessions
        self.completedInCycle = completedInCycle
        self.longBreakInterval = longBreakInterval
    }
}

enum DayKey {
    static func make(for date: Date, calendar: Calendar) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d-%02d-%02d",
            components.year ?? 0,
            components.month ?? 0,
            components.day ?? 0
        )
    }
}
