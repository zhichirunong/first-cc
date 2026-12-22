import Foundation
import PomodoroCore

// 轻量测试工具：这台机器只安装了命令行工具链（没有 XCTest），
// 所以用 `swift run PomodoroCoreTests` 直接运行，不依赖任何测试框架。
@MainActor private var failures: [String] = []
@MainActor private var currentTestName = ""
@MainActor private var totalChecks = 0

@MainActor
func expect(_ condition: Bool, _ message: String = "", file: StaticString = #fileID, line: UInt = #line) {
    totalChecks += 1
    if !condition {
        let suffix = message.isEmpty ? "" : " — \(message)"
        failures.append("[\(currentTestName)] 断言失败\(suffix) (\(file):\(line))")
    }
}

@MainActor
struct PomodoroEngineTests {
    // MARK: - 测试辅助

    private final class TestClock {
        var now: Date
        init(_ now: Date) { self.now = now }
        func advance(_ seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }
    }

    private struct Harness {
        let engine: PomodoroEngine
        let clock: TestClock
        let defaults: UserDefaults
        let suiteName: String
        let calendar: Calendar
    }

    private func makeCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return calendar
    }

    private func makeDate(
        _ calendar: Calendar,
        year: Int = 2026,
        month: Int = 12,
        day: Int = 21,
        hour: Int = 9,
        minute: Int = 0,
        second: Int = 0
    ) -> Date {
        calendar.date(from: DateComponents(
            year: year, month: month, day: day, hour: hour, minute: minute, second: second
        ))!
    }

    private func makeHarness(
        settings: PomodoroSettings? = nil,
        at date: Date? = nil
    ) -> Harness {
        let calendar = makeCalendar()
        let suiteName = "PomodoroEngineTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let clock = TestClock(date ?? makeDate(calendar))
        let engine = PomodoroEngine(defaults: defaults, clock: { clock.now }, calendar: calendar)
        if let settings {
            engine.updateSettings(settings)
        }
        return Harness(engine: engine, clock: clock, defaults: defaults, suiteName: suiteName, calendar: calendar)
    }

    private func cleanup(_ harness: Harness) {
        harness.defaults.removePersistentDomain(forName: harness.suiteName)
    }

    /// 跑完一个完整的专注阶段（默认 25 分钟），并触发一次 tick。
    private func completeFocus(_ harness: Harness, minutes: Int = 25) {
        harness.engine.start()
        harness.clock.advance(TimeInterval(minutes * 60))
        harness.engine.tick()
    }

    // MARK: - 初始状态

    func testInitialState() {
        let h = makeHarness()
        defer { cleanup(h) }
        let engine = h.engine

        expect((engine.phase) == (.focus))
        expect((engine.settings) == (PomodoroSettings()))
        expect(abs((engine.remaining) - (1500)) <= 0.001)
        expect(abs((engine.sessionTotal) - (1500)) <= 0.001)
        expect(abs((engine.progress) - (1)) <= 0.001)
        expect(!(engine.isRunning))
        expect(!(engine.hasStartedCurrentSession))
        expect((engine.completedInCycle) == (0))
        expect((engine.today) == (DayRecord()))
        expect((engine.history.count) == (0))

        // 未启动时时间流逝不会影响倒计时。
        h.clock.advance(600)
        engine.tick()
        expect(abs((engine.remaining) - (1500)) <= 0.001)
        expect(!(engine.isRunning))
    }

    // MARK: - 开始 / 暂停 / 继续

    func testStartTickPauseAndResume() {
        let h = makeHarness()
        defer { cleanup(h) }
        let engine = h.engine

        engine.start()
        expect(engine.isRunning)
        expect(engine.hasStartedCurrentSession)

        h.clock.advance(10)
        engine.tick()
        expect(abs((engine.remaining) - (1490)) <= 0.001)
        expect(abs((engine.progress) - (1490.0 / 1500.0)) <= 0.0001)

        engine.pause()
        expect(!(engine.isRunning))
        expect(engine.hasStartedCurrentSession)
        expect(abs((engine.remaining) - (1490)) <= 0.001)

        // 暂停期间时间流逝不影响剩余时间。
        h.clock.advance(300)
        engine.tick()
        expect(abs((engine.remaining) - (1490)) <= 0.001)

        engine.start()
        expect(engine.isRunning)
        h.clock.advance(1490)
        engine.tick()

        // 专注结束：自动进入短休息（默认自动开始休息）。
        expect((engine.phase) == (.shortBreak))
        expect(abs((engine.remaining) - (300)) <= 0.001)
        expect(engine.isRunning)
        expect(engine.hasStartedCurrentSession)
        expect((engine.completedInCycle) == (1))
        expect((engine.today) == (DayRecord(sessions: 1, focusMinutes: 25)))
        expect(abs((engine.progress) - (1)) <= 0.001)
    }

    func testToggleSwitchesBetweenStartAndPause() {
        let h = makeHarness()
        defer { cleanup(h) }
        let engine = h.engine

        engine.toggle()
        expect(engine.isRunning)
        h.clock.advance(5)
        engine.tick()
        engine.toggle()
        expect(!(engine.isRunning))
        expect(abs((engine.remaining) - (1495)) <= 0.001)
        engine.toggle()
        expect(engine.isRunning)
    }

    func testPauseAtExactZeroCompletesSession() {
        let h = makeHarness()
        defer { cleanup(h) }
        let engine = h.engine

        engine.start()
        h.clock.advance(1500)
        engine.pause()

        expect((engine.phase) == (.shortBreak))
        expect((engine.today.sessions) == (1))
        expect(engine.isRunning)
    }

    func testBreakCompletionReturnsToIdleFocusByDefault() {
        let h = makeHarness()
        defer { cleanup(h) }
        let engine = h.engine

        completeFocus(h)
        expect((engine.phase) == (.shortBreak))

        h.clock.advance(300)
        engine.tick()

        expect((engine.phase) == (.focus))
        expect(!(engine.isRunning))
        expect(!(engine.hasStartedCurrentSession))
        expect(abs((engine.remaining) - (1500)) <= 0.001)
        expect((engine.completedInCycle) == (1))
        expect((engine.today) == (DayRecord(sessions: 1, focusMinutes: 25)))
    }

    // MARK: - 自动开始

    func testAutoStartPreferencesAreRespected() {
        let h = makeHarness(settings: PomodoroSettings(autoStartBreaks: false, autoStartFocus: false))
        defer { cleanup(h) }
        let engine = h.engine

        completeFocus(h)
        expect((engine.phase) == (.shortBreak))
        expect(!(engine.isRunning))
        expect(!(engine.hasStartedCurrentSession))
        expect(abs((engine.remaining) - (300)) <= 0.001)

        // 手动开始休息。
        engine.start()
        h.clock.advance(300)
        engine.tick()
        expect((engine.phase) == (.focus))
        expect(!(engine.isRunning))
        expect(!(engine.hasStartedCurrentSession))
        expect(abs((engine.remaining) - (1500)) <= 0.001)
        expect((engine.today.sessions) == (1))

        // 打开两个自动开始选项。
        engine.updateSettings(PomodoroSettings(autoStartBreaks: true, autoStartFocus: true))
        completeFocus(h)
        expect((engine.phase) == (.shortBreak))
        expect(engine.isRunning)
        expect(abs((engine.remaining) - (300)) <= 0.001)

        h.clock.advance(300)
        engine.tick()
        expect((engine.phase) == (.focus))
        expect(engine.isRunning)
        expect(engine.hasStartedCurrentSession)
        expect(abs((engine.remaining) - (1500)) <= 0.001)
        expect((engine.today.sessions) == (2))
    }

    func testContinuousFlowWithAutoStartAndIntervalTwo() {
        let h = makeHarness(settings: PomodoroSettings(
            focusMinutes: 1,
            shortBreakMinutes: 1,
            longBreakMinutes: 2,
            longBreakInterval: 2,
            autoStartBreaks: true,
            autoStartFocus: true
        ))
        defer { cleanup(h) }
        let engine = h.engine

        engine.start()

        h.clock.advance(60)
        engine.tick()
        expect((engine.phase) == (.shortBreak))
        expect(engine.isRunning)
        expect((engine.completedInCycle) == (1))

        h.clock.advance(60)
        engine.tick()
        expect((engine.phase) == (.focus))
        expect(engine.isRunning)
        expect(abs((engine.remaining) - (60)) <= 0.001)

        h.clock.advance(60)
        engine.tick()
        expect((engine.phase) == (.longBreak))
        expect(engine.isRunning)
        expect(abs((engine.remaining) - (120)) <= 0.001)
        expect((engine.completedInCycle) == (2))
        expect((engine.today) == (DayRecord(sessions: 2, focusMinutes: 2)))

        h.clock.advance(120)
        engine.tick()
        expect((engine.phase) == (.focus))
        expect(engine.isRunning)
        expect((engine.completedInCycle) == (0))
        expect(abs((engine.remaining) - (60)) <= 0.001)
        expect((engine.today) == (DayRecord(sessions: 2, focusMinutes: 2)))
    }

    // MARK: - 长休息循环

    func testFourPomodorosLeadToLongBreakAndResetCycle() {
        let h = makeHarness()
        defer { cleanup(h) }
        let engine = h.engine

        for index in 1...3 {
            completeFocus(h)
            expect((engine.phase) == (.shortBreak), "第 \(index) 个番茄后应是短休息")
            expect((engine.completedInCycle) == (index))
            engine.skip()
            expect((engine.phase) == (.focus))
            expect(!(engine.isRunning))
        }

        completeFocus(h)
        expect((engine.phase) == (.longBreak))
        expect((engine.completedInCycle) == (4))
        expect(abs((engine.remaining) - (900)) <= 0.001)
        expect(engine.isRunning)
        expect((engine.today) == (DayRecord(sessions: 4, focusMinutes: 100)))
        expect((engine.displayedCompletedInCycle) == (4))

        // 长休息自然结束后，本轮进度归零，今日统计不变。
        h.clock.advance(900)
        engine.tick()
        expect((engine.phase) == (.focus))
        expect((engine.completedInCycle) == (0))
        expect(!(engine.isRunning))
        expect((engine.today) == (DayRecord(sessions: 4, focusMinutes: 100)))
        expect(abs((engine.remaining) - (1500)) <= 0.001)
    }

    // MARK: - 跳过与手动切换

    func testSkipFocusDoesNotRecordCredit() {
        let h = makeHarness()
        defer { cleanup(h) }
        let engine = h.engine

        engine.start()
        h.clock.advance(100)
        engine.tick()
        engine.skip()

        expect((engine.phase) == (.shortBreak))
        expect(!(engine.isRunning))
        expect(!(engine.hasStartedCurrentSession))
        expect(abs((engine.remaining) - (300)) <= 0.001)
        expect((engine.completedInCycle) == (0))
        expect((engine.today) == (DayRecord()))

        engine.skip()
        expect((engine.phase) == (.focus))
        expect(abs((engine.remaining) - (1500)) <= 0.001)
    }

    func testSkipLongBreakResetsCycleWithoutCredit() {
        let h = makeHarness(settings: PomodoroSettings(longBreakInterval: 2))
        defer { cleanup(h) }

        completeFocus(h)
        h.engine.skip() // 短休息 → 专注
        completeFocus(h)
        expect((h.engine.phase) == (.longBreak))
        expect((h.engine.completedInCycle) == (2))
        expect(h.engine.isRunning)

        h.engine.skip()
        expect((h.engine.phase) == (.focus))
        expect(!(h.engine.isRunning))
        expect((h.engine.completedInCycle) == (0))
        expect((h.engine.today) == (DayRecord(sessions: 2, focusMinutes: 50)))
        expect(abs((h.engine.remaining) - (1500)) <= 0.001)
    }

    func testSkipLongBreakAfterManualSwitchResetsCycle() {
        let h = makeHarness()
        defer { cleanup(h) }
        let engine = h.engine

        completeFocus(h)
        engine.skip() // → focus
        engine.selectPhase(.longBreak)
        expect((engine.completedInCycle) == (1))

        engine.skip()
        expect((engine.phase) == (.focus))
        expect((engine.completedInCycle) == (0))
        expect((engine.today.sessions) == (1))
    }

    func testSelectPhaseStopsTimerAndKeepsCycleProgress() {
        let h = makeHarness()
        defer { cleanup(h) }
        let engine = h.engine

        completeFocus(h)
        engine.skip() // 现在在专注阶段，本轮完成 1 个
        engine.start()
        h.clock.advance(60)
        engine.tick()
        expect(engine.isRunning)

        engine.selectPhase(.shortBreak)
        expect((engine.phase) == (.shortBreak))
        expect(!(engine.isRunning))
        expect(!(engine.hasStartedCurrentSession))
        expect(abs((engine.remaining) - (300)) <= 0.001)
        expect((engine.completedInCycle) == (1))
        expect((engine.today.sessions) == (1))

        // 选择当前阶段是空操作，不会打断正在进行的计时。
        engine.start()
        h.clock.advance(30)
        engine.tick()
        engine.selectPhase(.shortBreak)
        expect(engine.isRunning)
        expect(abs((engine.remaining) - (270)) <= 0.001)

        engine.selectPhase(.longBreak)
        expect(!(engine.isRunning))
        expect(abs((engine.remaining) - (900)) <= 0.001)
    }

    // MARK: - 重置

    func testResetRestoresFullDurationAndKeepsStats() {
        let h = makeHarness()
        defer { cleanup(h) }
        let engine = h.engine

        completeFocus(h)
        engine.skip() // → focus
        engine.start()
        h.clock.advance(100)
        engine.tick()
        engine.pause()
        expect(abs((engine.remaining) - (1400)) <= 0.001)

        engine.reset()
        expect(!(engine.isRunning))
        expect(!(engine.hasStartedCurrentSession))
        expect(abs((engine.remaining) - (1500)) <= 0.001)
        expect(abs((engine.sessionTotal) - (1500)) <= 0.001)
        expect((engine.completedInCycle) == (1))
        expect((engine.today.sessions) == (1))
    }

    func testResetWhileRunningStopsTimer() {
        let h = makeHarness()
        defer { cleanup(h) }
        let engine = h.engine

        engine.start()
        h.clock.advance(10)
        engine.tick()
        engine.reset()
        h.clock.advance(60)
        engine.tick()

        expect(!(engine.isRunning))
        expect(abs((engine.remaining) - (1500)) <= 0.001)
        expect((engine.today) == (DayRecord()))
    }

    // MARK: - 设置

    func testUpdateSettingsWhilePristineUpdatesCurrentDuration() {
        let h = makeHarness()
        defer { cleanup(h) }
        let engine = h.engine

        engine.updateSettings(PomodoroSettings(focusMinutes: 50, shortBreakMinutes: 10, longBreakMinutes: 20, longBreakInterval: 3))
        expect(abs((engine.remaining) - (3000)) <= 0.001)
        expect(abs((engine.sessionTotal) - (3000)) <= 0.001)

        engine.selectPhase(.shortBreak)
        expect(abs((engine.remaining) - (600)) <= 0.001)

        // 修改专注时长不应影响当前处于空闲状态的短休息。
        engine.updateSettings(PomodoroSettings(focusMinutes: 30, shortBreakMinutes: 10, longBreakMinutes: 20, longBreakInterval: 3))
        expect(abs((engine.remaining) - (600)) <= 0.001)

        engine.selectPhase(.focus)
        expect(abs((engine.remaining) - (1800)) <= 0.001)
    }

    func testUpdateSettingsWhileRunningKeepsCurrentSessionIntact() {
        let h = makeHarness()
        defer { cleanup(h) }
        let engine = h.engine

        engine.start()
        h.clock.advance(60)
        engine.tick()

        engine.updateSettings(PomodoroSettings(focusMinutes: 50))
        expect((engine.settings.focusMinutes) == (50))
        expect(abs((engine.sessionTotal) - (1500)) <= 0.001)
        expect(abs((engine.remaining) - (1440)) <= 0.001)

        // 当前这一轮仍按开始时的 25 分钟结束，并记入 25 分钟。
        h.clock.advance(1440)
        engine.tick()
        expect((engine.phase) == (.shortBreak))
        expect((engine.today) == (DayRecord(sessions: 1, focusMinutes: 25)))

        // 重置后套用新时长。
        engine.reset()
        expect(abs((engine.remaining) - (300)) <= 0.001) // 仍处于短休息
        expect(abs((engine.sessionTotal) - (300)) <= 0.001)
        engine.skip()
        expect(abs((engine.remaining) - (3000)) <= 0.001)

        completeFocus(h, minutes: 50)
        expect((engine.today) == (DayRecord(sessions: 2, focusMinutes: 75)))
    }

    func testSettingsAreClamped() {
        let h = makeHarness()
        defer { cleanup(h) }
        let engine = h.engine

        engine.updateSettings(PomodoroSettings(
            focusMinutes: 0,
            shortBreakMinutes: 999,
            longBreakMinutes: -5,
            longBreakInterval: 99
        ))

        expect((engine.settings.focusMinutes) == (PomodoroSettings.focusMinutesRange.lowerBound))
        expect((engine.settings.shortBreakMinutes) == (PomodoroSettings.shortBreakMinutesRange.upperBound))
        expect((engine.settings.longBreakMinutes) == (PomodoroSettings.longBreakMinutesRange.lowerBound))
        expect((engine.settings.longBreakInterval) == (PomodoroSettings.longBreakIntervalRange.upperBound))
        expect(abs((engine.remaining) - (60)) <= 0.001)
    }

    func testShorteningIntervalClampsDisplayedCycleProgress() {
        let h = makeHarness(settings: PomodoroSettings(longBreakInterval: 4))
        defer { cleanup(h) }
        let engine = h.engine

        completeFocus(h) // 1
        engine.skip()
        completeFocus(h) // 2
        engine.skip()
        completeFocus(h) // 3
        expect((engine.completedInCycle) == (3))

        engine.updateSettings(PomodoroSettings(longBreakInterval: 2))
        expect((engine.completedInCycle) == (2))
        expect((engine.displayedCompletedInCycle) == (2))

        // 下一次专注结束就应该进入长休息。
        engine.skip()
        completeFocus(h)
        expect((engine.phase) == (.longBreak))
    }

    func testResetStatsClearsHistoryButKeepsSettings() {
        let h = makeHarness(settings: PomodoroSettings(focusMinutes: 30, autoStartBreaks: false))
        defer { cleanup(h) }
        let engine = h.engine

        completeFocus(h, minutes: 30)
        expect((engine.today) == (DayRecord(sessions: 1, focusMinutes: 30)))

        engine.resetStats()
        expect((engine.history.count) == (0))
        expect((engine.today) == (DayRecord()))
        expect((engine.settings.focusMinutes) == (30))
        expect(!(engine.settings.autoStartBreaks))
    }

    // MARK: - 持久化与跨天

    func testSettingsAndHistoryPersistAcrossLaunches() {
        let h = makeHarness()
        defer { cleanup(h) }

        let custom = PomodoroSettings(
            focusMinutes: 30,
            shortBreakMinutes: 7,
            longBreakMinutes: 20,
            longBreakInterval: 3,
            autoStartBreaks: false,
            autoStartFocus: true,
            soundEnabled: false,
            notificationsEnabled: true
        )
        h.engine.updateSettings(custom)
        completeFocus(h, minutes: 30)

        let reloaded = PomodoroEngine(defaults: h.defaults, clock: { h.clock.now }, calendar: h.calendar)
        expect((reloaded.settings) == (custom))
        expect((reloaded.phase) == (.focus))
        expect(abs((reloaded.remaining) - (30 * 60)) <= 0.001)
        expect((reloaded.today) == (DayRecord(sessions: 1, focusMinutes: 30)))
        expect((reloaded.history.count) == (1))
    }

    func testDailyRolloverStartsFreshCountButKeepsHistory() {
        let h = makeHarness(at: makeDate(makeCalendar(), day: 21, hour: 10))
        defer { cleanup(h) }
        let engine = h.engine

        completeFocus(h) // 第 1 天完成 1 个，进入自动开始的短休息
        expect((engine.today) == (DayRecord(sessions: 1, focusMinutes: 25)))
        let firstDayKey = engine.todayKey

        // 跨到第二天；下一次心跳先结束第一天的短休息。
        h.clock.now = makeDate(h.calendar, day: 22, hour: 0, minute: 1)
        engine.tick()

        expect((engine.todayKey) != (firstDayKey))
        expect((engine.phase) == (.focus))
        expect(!(engine.isRunning))
        expect((engine.today) == (DayRecord()))
        expect((engine.history[firstDayKey]) == (DayRecord(sessions: 1, focusMinutes: 25)))
        expect((engine.history.count) == (1))

        completeFocus(h)
        expect((engine.today) == (DayRecord(sessions: 1, focusMinutes: 25)))
        expect((engine.history.count) == (2))
    }

    // MARK: - 回调事件

    func testCompletionAndStartCallbacks() {
        let h = makeHarness()
        defer { cleanup(h) }
        let engine = h.engine

        var completions: [(SessionCompletion, PomodoroSettings)] = []
        var startNotifications: [Bool] = []
        engine.onSessionComplete = { completion, settings in
            completions.append((completion, settings))
        }
        engine.onTimerStarted = { notificationsEnabled in
            startNotifications.append(notificationsEnabled)
        }

        // 专注结束
        engine.start()
        expect((startNotifications) == ([true]))
        h.clock.advance(1500)
        engine.tick()
        expect((completions.count) == (1))
        expect((completions[0].0) == (SessionCompletion(
            finished: .focus,
            next: .shortBreak,
            autoStarted: true,
            todaySessions: 1,
            completedInCycle: 1,
            longBreakInterval: 4
        )))
        expect((completions[0].1) == (engine.settings))

        // 短休息结束
        h.clock.advance(300)
        engine.tick()
        expect((completions.count) == (2))
        expect((completions[1].0) == (SessionCompletion(
            finished: .shortBreak,
            next: .focus,
            autoStarted: false,
            todaySessions: 1,
            completedInCycle: 1,
            longBreakInterval: 4
        )))

        // 关闭通知后重新开始，开始事件应携带 false。
        var settings = engine.settings
        settings.notificationsEnabled = false
        engine.updateSettings(settings)
        engine.reset()
        expect(engine.onTimerStarted != nil)
        engine.start()
        expect((startNotifications) == ([true, false]))
    }

    func testProgressDecreasesOverTime() {
        let h = makeHarness()
        defer { cleanup(h) }
        let engine = h.engine

        engine.start()
        h.clock.advance(375)
        engine.tick()
        expect(abs((engine.progress) - (0.75)) <= 0.0001)
        expect(abs((engine.remaining) - (1125)) <= 0.001)

        engine.reset()
        expect(abs((engine.progress) - (1)) <= 0.001)
    }
}


extension PomodoroEngineTests {
    /// 依次运行全部用例，返回（通过数，失败数）。
    @MainActor
    func runAllTests() -> (passed: Int, failed: Int) {
        let cases: [(String, () -> Void)] = [
            ("初始状态", testInitialState),
            ("开始 / 推进 / 暂停 / 继续 / 完成", testStartTickPauseAndResume),
            ("toggle 在开始与暂停间切换", testToggleSwitchesBetweenStartAndPause),
            ("恰好归零时暂停按完成处理", testPauseAtExactZeroCompletesSession),
            ("休息结束回到待开始的专注", testBreakCompletionReturnsToIdleFocusByDefault),
            ("自动开始开关", testAutoStartPreferencesAreRespected),
            ("自动开始连续流转 + 两个番茄后长休息", testContinuousFlowWithAutoStartAndIntervalTwo),
            ("四个番茄后进入长休息并重置本轮", testFourPomodorosLeadToLongBreakAndResetCycle),
            ("跳过专注不计入统计", testSkipFocusDoesNotRecordCredit),
            ("跳过长休息重置本轮", testSkipLongBreakResetsCycleWithoutCredit),
            ("手动进入长休息后跳过的行为", testSkipLongBreakAfterManualSwitchResetsCycle),
            ("手动切换阶段", testSelectPhaseStopsTimerAndKeepsCycleProgress),
            ("重置恢复完整时长并保留统计", testResetRestoresFullDurationAndKeepsStats),
            ("运行中重置会停止计时", testResetWhileRunningStopsTimer),
            ("空闲时修改设置立即生效", testUpdateSettingsWhilePristineUpdatesCurrentDuration),
            ("运行中修改设置不影响当前这一轮", testUpdateSettingsWhileRunningKeepsCurrentSessionIntact),
            ("设置值范围校验", testSettingsAreClamped),
            ("缩短长休息间隔时的进度处理", testShorteningIntervalClampsDisplayedCycleProgress),
            ("清除统计数据保留设置", testResetStatsClearsHistoryButKeepsSettings),
            ("设置和历史跨启动持久化", testSettingsAndHistoryPersistAcrossLaunches),
            ("跨天后今日统计归零", testDailyRolloverStartsFreshCountButKeepsHistory),
            ("完成与开始回调事件", testCompletionAndStartCallbacks),
            ("进度比例随时间下降", testProgressDecreasesOverTime)
        ]

        var passed = 0
        var failed = 0
        for (name, run) in cases {
            currentTestName = name
            let failuresBefore = failures.count
            let checksBefore = totalChecks
            run()
            if failures.count == failuresBefore {
                passed += 1
                print("  ✓ \(name)  (\(totalChecks - checksBefore) 项检查)")
            } else {
                failed += 1
                print("  ✗ \(name)")
                for failure in failures[failuresBefore...] {
                    print("      \(failure)")
                }
            }
        }
        return (passed, failed)
    }
}
