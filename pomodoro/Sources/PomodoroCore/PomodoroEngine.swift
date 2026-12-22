import Combine
import Foundation

private let settingsStorageKey = "pomodoro.settings.v1"
private let historyStorageKey = "pomodoro.history.v1"
private let maxStoredDays = 400

/// 番茄钟的核心状态机。
///
/// 计时基于「结束时间」而不是逐秒累加，所以界面卡顿或系统休眠都不会让倒计时变慢。
/// 引擎本身不依赖 SwiftUI，时间来源通过 `clock` 注入，方便单元测试。
@MainActor
public final class PomodoroEngine: ObservableObject {
    @Published public private(set) var settings: PomodoroSettings
    @Published public private(set) var phase: Phase = .focus
    /// 当前阶段剩余秒数（浮点，用于让进度环平滑移动）。
    @Published public private(set) var remaining: TimeInterval
    /// 当前阶段开始时的总秒数。计时途中修改设置不会改变它。
    @Published public private(set) var sessionTotal: TimeInterval
    @Published public private(set) var isRunning = false
    /// 当前阶段是否已经启动过（用来区分「未开始」和「暂停后继续」）。
    @Published public private(set) var hasStartedCurrentSession = false
    /// 本轮已经完成的专注次数，达到 `longBreakInterval` 后进入长休息。
    @Published public private(set) var completedInCycle = 0
    @Published public private(set) var history: [String: DayRecord]
    @Published public private(set) var todayKey: String

    /// 阶段自然结束时调用，参数为结束事件与当时生效的设置。
    public var onSessionComplete: ((SessionCompletion, PomodoroSettings) -> Void)?
    /// 用户开始计时时调用，参数表示是否开启了系统通知。
    public var onTimerStarted: ((Bool) -> Void)?

    private let defaults: UserDefaults
    private let clock: () -> Date
    private let calendar: Calendar
    private var endDate: Date?
    private var ticker: Timer?

    public init(
        defaults: UserDefaults = .standard,
        clock: @escaping () -> Date = Date.init,
        calendar: Calendar = .current
    ) {
        let loadedSettings = Self.loadSettings(from: defaults)
        let loadedHistory = Self.loadHistory(from: defaults)
        let initialTotal = loadedSettings.duration(for: .focus)

        self.defaults = defaults
        self.clock = clock
        self.calendar = calendar
        self.settings = loadedSettings
        self.history = loadedHistory
        self.todayKey = DayKey.make(for: clock(), calendar: calendar)
        self.remaining = initialTotal
        self.sessionTotal = initialTotal
    }

    // MARK: - 派生状态

    public var today: DayRecord {
        history[todayKey] ?? DayRecord()
    }

    /// 剩余时间占当前阶段总时长的比例，范围 0...1。
    public var progress: Double {
        guard sessionTotal > 0 else { return 0 }
        return min(max(remaining / sessionTotal, 0), 1)
    }

    /// 用于展示的本轮完成数（设置里的间隔调小后不会超过上限）。
    public var displayedCompletedInCycle: Int {
        min(completedInCycle, settings.longBreakInterval)
    }

    // MARK: - 时钟

    /// 启动 0.2 秒一次的主线程心跳。重复调用无副作用。
    public func startClock() {
        guard ticker == nil else { return }
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tick()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    public func stopClock() {
        ticker?.invalidate()
        ticker = nil
    }

    // MARK: - 计时控制

    public func toggle() {
        if isRunning {
            pause()
        } else {
            start()
        }
    }

    public func start() {
        guard !isRunning else { return }
        let now = clock()
        refreshDay(now: now)
        if remaining <= 0 {
            sessionTotal = settings.duration(for: phase)
            remaining = sessionTotal
        }
        endDate = now.addingTimeInterval(remaining)
        isRunning = true
        hasStartedCurrentSession = true
        onTimerStarted?(settings.notificationsEnabled)
    }

    public func pause() {
        guard isRunning, let endDate else { return }
        let now = clock()
        let left = endDate.timeIntervalSince(now)
        if left <= 0 {
            // 恰好走到终点：直接按阶段结束处理。
            tick()
            return
        }
        remaining = left
        isRunning = false
        self.endDate = nil
    }

    /// 把当前阶段恢复到完整时长并停止。不会改变本轮进度和今日统计。
    public func reset() {
        isRunning = false
        endDate = nil
        hasStartedCurrentSession = false
        sessionTotal = settings.duration(for: phase)
        remaining = sessionTotal
    }

    /// 跳过当前阶段，不给未完成的专注记入统计。
    ///
    /// 跳过专注会直接进入短休息；跳过长休息会把本轮进度归零；跳过休息则进入专注。
    public func skip() {
        let now = clock()
        refreshDay(now: now)
        isRunning = false
        endDate = nil
        let next: Phase
        switch phase {
        case .focus:
            next = .shortBreak
        case .shortBreak:
            next = .focus
        case .longBreak:
            completedInCycle = 0
            next = .focus
        }
        move(to: next)
    }

    /// 手动切换到指定阶段：停止计时并恢复该阶段的完整时长，不影响本轮已完成数。
    public func selectPhase(_ newPhase: Phase) {
        guard newPhase != phase else { return }
        refreshDay(now: clock())
        isRunning = false
        endDate = nil
        move(to: newPhase)
    }

    /// 由内部心跳或测试驱动的单次推进。
    public func tick() {
        let now = clock()
        refreshDay(now: now)
        guard isRunning, let endDate else { return }
        let left = endDate.timeIntervalSince(now)
        if left > 0 {
            remaining = left
        } else {
            finishSession(now: now)
        }
    }

    // MARK: - 设置与统计

    /// 更新设置并自动保存。未开始的阶段会立刻套用新时长。
    public func updateSettings(_ newSettings: PomodoroSettings) {
        let clamped = newSettings.clamped()
        guard clamped != settings else { return }
        let wasPristine = !hasStartedCurrentSession && !isRunning
        settings = clamped
        saveSettings()
        completedInCycle = min(completedInCycle, clamped.longBreakInterval)
        if wasPristine {
            sessionTotal = clamped.duration(for: phase)
            remaining = sessionTotal
        }
    }

    /// 清除全部历史统计，保留用户设置。
    public func resetStats() {
        history = [:]
        saveHistory()
    }

    // MARK: - 内部逻辑

    private func finishSession(now: Date) {
        let finished = phase
        let next: Phase
        switch finished {
        case .focus:
            completedInCycle += 1
            recordFocusCompletion(now: now)
            next = completedInCycle >= settings.longBreakInterval ? .longBreak : .shortBreak
        case .shortBreak:
            next = .focus
        case .longBreak:
            completedInCycle = 0
            next = .focus
        }

        move(to: next)

        let shouldAutoStart = next == .focus ? settings.autoStartFocus : settings.autoStartBreaks
        if shouldAutoStart {
            isRunning = true
            hasStartedCurrentSession = true
            endDate = now.addingTimeInterval(remaining)
        } else {
            isRunning = false
            endDate = nil
        }

        let completion = SessionCompletion(
            finished: finished,
            next: next,
            autoStarted: shouldAutoStart,
            todaySessions: today.sessions,
            completedInCycle: completedInCycle,
            longBreakInterval: settings.longBreakInterval
        )
        onSessionComplete?(completion, settings)
    }

    private func move(to newPhase: Phase) {
        phase = newPhase
        sessionTotal = settings.duration(for: newPhase)
        remaining = sessionTotal
        hasStartedCurrentSession = false
    }

    private func recordFocusCompletion(now: Date) {
        let key = DayKey.make(for: now, calendar: calendar)
        var record = history[key] ?? DayRecord()
        record.sessions += 1
        record.focusMinutes += Int((sessionTotal / 60).rounded())
        history[key] = record

        if history.count > maxStoredDays {
            let excess = history.count - maxStoredDays
            for oldKey in history.keys.sorted().prefix(excess) {
                history.removeValue(forKey: oldKey)
            }
        }
        saveHistory()
    }

    private func refreshDay(now: Date) {
        let key = DayKey.make(for: now, calendar: calendar)
        if key != todayKey {
            todayKey = key
        }
    }

    // MARK: - 持久化

    private func saveSettings() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: settingsStorageKey)
    }

    private func saveHistory() {
        guard let data = try? JSONEncoder().encode(history) else { return }
        defaults.set(data, forKey: historyStorageKey)
    }

    private static func loadSettings(from defaults: UserDefaults) -> PomodoroSettings {
        guard
            let data = defaults.data(forKey: settingsStorageKey),
            let decoded = try? JSONDecoder().decode(PomodoroSettings.self, from: data)
        else {
            return PomodoroSettings()
        }
        return decoded.clamped()
    }

    private static func loadHistory(from defaults: UserDefaults) -> [String: DayRecord] {
        guard
            let data = defaults.data(forKey: historyStorageKey),
            let decoded = try? JSONDecoder().decode([String: DayRecord].self, from: data)
        else {
            return [:]
        }
        return decoded
    }
}
