import Foundation
import SleepCore

// 轻量测试工具：不依赖 XCTest，直接通过 `swift run SleepCoreTests` 运行。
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
func expectEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String = "", file: StaticString = #fileID, line: UInt = #line) {
    totalChecks += 1
    if actual != expected {
        let suffix = message.isEmpty ? "" : " — \(message)"
        failures.append("[\(currentTestName)] 期望 \(expected)，实际 \(actual)\(suffix) (\(file):\(line))")
    }
}

@MainActor
func expectClose(_ actual: Double, _ expected: Double, accuracy: Double = 0.001, _ message: String = "", file: StaticString = #fileID, line: UInt = #line) {
    totalChecks += 1
    if abs(actual - expected) > accuracy {
        let suffix = message.isEmpty ? "" : " — \(message)"
        failures.append("[\(currentTestName)] 期望 \(expected) ± \(accuracy)，实际 \(actual)\(suffix) (\(file):\(line))")
    }
}

@MainActor
struct SleepCoreTests {
    // MARK: - 测试辅助

    let cal: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return calendar
    }()

    var now: Date { date(2026, 12, 21, 18, 0, 0) }

    func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, _ second: Int = 0) -> Date {
        cal.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second))!
    }

    func makeClip(
        path: String = "/recordings/20261221_200000.mp4",
        start: Date,
        duration: TimeInterval
    ) -> ClipInfo {
        ClipInfo(
            path: path,
            fileName: (path as NSString).lastPathComponent,
            start: start,
            detectedStart: start,
            startSource: .filename,
            duration: duration,
            fileSize: 1_000,
            modificationDate: start.addingTimeInterval(duration)
        )
    }

    func makeActivity(
        start: Date,
        count: Int,
        interval: TimeInterval = 5,
        score: (Int) -> Double
    ) -> [TimedActivity] {
        (0..<count).map { index in
            TimedActivity(time: start.addingTimeInterval(Double(index) * interval), score: score(index))
        }
    }

    func makeTempDirectory(_ label: String) -> URL {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("SleepCoreTests-\(label)-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    // MARK: - 文件名时间识别

    func testClipTimeResolverFileNames() {
        let expected = date(2026, 12, 21, 21, 35, 0)
        let names = [
            "20261221_213500.mp4",
            "MIOT_2026-12-21_21-35-00_001.mp4",
            "20261221213500.mp4",
            "camera-2026.12.21 21.35.mp4",
            "2026-12-21T21:35:00.mp4",
            "VID_20261221_213500_0.MOV"
        ]
        for name in names {
            expectEqual(ClipTimeResolver.parseFileName(name, now: now, calendar: cal), expected, name)
        }

        // 无秒的写法按 0 秒处理
        expectEqual(ClipTimeResolver.parseFileName("clip_20261221_2135.mp4", now: now, calendar: cal), expected)

        // 米家 NAS 转存命名：起始时间_结束时间
        expectEqual(
            ClipTimeResolver.parseFileName("20250222_081500_082432.mp4", now: now, calendar: cal),
            date(2025, 2, 22, 8, 15, 0)
        )

        // Unix 时间戳（秒 / 毫秒）
        let epochExpected = Date(timeIntervalSince1970: 1_700_000_000)
        expectEqual(ClipTimeResolver.parseFileName("1700000000.mp4", now: now, calendar: cal), epochExpected)
        expectEqual(ClipTimeResolver.parseFileName("vid_1700000000000.mp4", now: now, calendar: cal), epochExpected)

        // 非法或不完整的时间
        expect(ClipTimeResolver.parseFileName("20260231_213500.mp4", now: now, calendar: cal) == nil, "2 月 31 日应被拒绝")
        expect(ClipTimeResolver.parseFileName("20261221.mp4", now: now, calendar: cal) == nil, "只有日期没有时间")
        expect(ClipTimeResolver.parseFileName("clip_12345.mp4", now: now, calendar: cal) == nil)
        expect(ClipTimeResolver.parseFileName("1234567890.mp4", now: now, calendar: cal) == nil, "超出合理年份的 10 位数字")
    }

    func testClipTimeResolverPrecedenceAndOffsets() {
        let metadata = date(2026, 12, 20, 22, 0, 0)

        // 文件名优先于元数据
        let r1 = ClipTimeResolver.resolve(
            fileName: "20261221_213500.mp4",
            metadataDate: metadata,
            fileCreationDate: nil,
            fileModificationDate: date(2026, 12, 21, 23, 0),
            duration: 600,
            now: now,
            calendar: cal
        )
        expectEqual(r1, ClipStartResolution(start: date(2026, 12, 21, 21, 35, 0), source: .filename))

        // 文件名不可用时用元数据
        let r2 = ClipTimeResolver.resolve(
            fileName: "camera.mp4",
            metadataDate: metadata,
            fileCreationDate: nil,
            fileModificationDate: date(2026, 12, 21, 23, 0),
            duration: 600,
            now: now,
            calendar: cal
        )
        expectEqual(r2, ClipStartResolution(start: metadata, source: .metadata))

        // 元数据无效（1970）时用 修改时间 - 时长
        let r3 = ClipTimeResolver.resolve(
            fileName: "camera.mp4",
            metadataDate: Date(timeIntervalSince1970: 0),
            fileCreationDate: date(2026, 12, 1, 0, 0),
            fileModificationDate: date(2026, 12, 21, 7, 0),
            duration: 3600,
            now: now,
            calendar: cal
        )
        expectEqual(r3, ClipStartResolution(start: date(2026, 12, 21, 6, 0, 0), source: .fileSystem))

        // 修改时间无效时退回文件创建时间
        let r4 = ClipTimeResolver.resolve(
            fileName: "camera.mp4",
            metadataDate: nil,
            fileCreationDate: date(2026, 12, 20, 20, 0),
            fileModificationDate: date(2010, 1, 1, 0, 0),
            duration: 600,
            now: now,
            calendar: cal
        )
        expectEqual(r4, ClipStartResolution(start: date(2026, 12, 20, 20, 0, 0), source: .fileSystem))

        // 手动校时优先级最高，并叠加整体偏移
        let manual = date(2026, 12, 21, 20, 0, 0)
        let r5 = ClipTimeResolver.resolve(
            fileName: "20261221_213500.mp4",
            metadataDate: metadata,
            fileCreationDate: nil,
            fileModificationDate: nil,
            duration: 600,
            manualStart: manual,
            globalOffset: 120,
            now: now,
            calendar: cal
        )
        expectEqual(r5, ClipStartResolution(start: date(2026, 12, 21, 20, 2, 0), source: .manual))

        // 整体偏移（负数）
        let r6 = ClipTimeResolver.resolve(
            fileName: "20261221_213500.mp4",
            metadataDate: nil,
            fileCreationDate: nil,
            fileModificationDate: nil,
            duration: 600,
            globalOffset: -300,
            now: now,
            calendar: cal
        )
        expectEqual(r6, ClipStartResolution(start: date(2026, 12, 21, 21, 30, 0), source: .filename))
    }

    func testPlausibilityWindow() {
        expect(!ClipTimeResolver.isPlausible(date(2014, 12, 31, 23, 0), now: now))
        expect(ClipTimeResolver.isPlausible(date(2015, 1, 2, 0, 0), now: now))
        expect(ClipTimeResolver.isPlausible(date(2026, 12, 23, 17, 59), now: now))
        expect(!ClipTimeResolver.isPlausible(date(2026, 12, 23, 18, 1), now: now))
        expect(!ClipTimeResolver.isPlausible(Date(timeIntervalSince1970: 0), now: now))
    }

    // MARK: - 睡眠日窗口

    func testSleepDayWindow() {
        let evening = SleepCalendar.window(containing: date(2026, 12, 21, 21, 0), calendar: cal)
        expectEqual(evening.start, date(2026, 12, 21, 12, 0))
        expectEqual(evening.end, date(2026, 12, 22, 12, 0))
        expectClose(evening.duration, 86_400)

        // 次日早上仍属于同一个睡眠日
        let morning = SleepCalendar.window(containing: date(2026, 12, 22, 7, 0), calendar: cal)
        expectEqual(morning.start, evening.start)
        expectEqual(morning.end, evening.end)

        // 过了次日中午进入下一个睡眠日
        let nextAfternoon = SleepCalendar.window(containing: date(2026, 12, 22, 13, 0), calendar: cal)
        expectEqual(nextAfternoon.start, date(2026, 12, 22, 12, 0))
        expectEqual(nextAfternoon.end, date(2026, 12, 23, 12, 0))

        // 中午之前属于前一天的睡眠日
        let beforeNoon = SleepCalendar.window(containing: date(2026, 12, 21, 11, 59, 59), calendar: cal)
        expectEqual(beforeNoon.start, date(2026, 12, 20, 12, 0))
        expectEqual(beforeNoon.end, date(2026, 12, 21, 12, 0))

        // 时间映射
        expectClose(evening.fraction(of: date(2026, 12, 22, 0, 0)), 0.5)
        expectClose(evening.fraction(of: date(2026, 12, 20, 0, 0)), 0)
        expectClose(evening.fraction(of: date(2026, 12, 25, 0, 0)), 1)
        expectEqual(evening.date(atFraction: 0.25), date(2026, 12, 21, 18, 0))
        expectEqual(evening.clamped(date(2026, 12, 20, 0, 0)), evening.start)
        expectEqual(evening.clamped(date(2026, 12, 25, 0, 0)), evening.end)
        expect(evening.contains(date(2026, 12, 21, 12, 0)))
        expect(!evening.contains(evening.end))
    }

    func testAllSleepWindows() {
        let clip1 = makeClip(path: "/a.mp4", start: date(2026, 12, 21, 20, 0), duration: 4 * 3600)
        let clip2 = makeClip(path: "/b.mp4", start: date(2026, 12, 22, 5, 0), duration: 3 * 3600)
        let nap = SleepEpisode(start: date(2026, 12, 22, 13, 0), end: date(2026, 12, 22, 14, 0))

        // now = 12-23 10:00 → 当前睡眠日从 12-22 12:00 开始
        let windows = SleepCalendar.allWindows(
            clips: [clip1, clip2],
            episodes: [nap],
            now: date(2026, 12, 23, 10, 0),
            calendar: cal
        )
        expectEqual(
            windows.map(\.start),
            [date(2026, 12, 22, 12, 0), date(2026, 12, 21, 12, 0)]
        )

        // 恰好在次日 12:00 结束的片段不会产生多余睡眠日
        let boundaryClip = makeClip(path: "/long.mp4", start: date(2026, 12, 21, 20, 0), duration: 16 * 3600)
        let onlyOne = SleepCalendar.allWindows(
            clips: [boundaryClip],
            episodes: [],
            now: date(2026, 12, 21, 21, 0),
            calendar: cal
        )
        expectEqual(onlyOne.count, 1)
        expectEqual(onlyOne.first?.start, date(2026, 12, 21, 12, 0))
    }

    // MARK: - 标注校验

    func testEpisodeValidation() {
        let window = SleepCalendar.window(containing: date(2026, 12, 21, 21, 0), calendar: cal)
        let existing = SleepEpisode(start: date(2026, 12, 21, 21, 30), end: date(2026, 12, 22, 7, 10))

        // 不重叠的午睡
        expect(AnnotationRules.validate(
            start: date(2026, 12, 21, 13, 0),
            end: date(2026, 12, 21, 14, 0),
            in: window,
            against: [existing]
        ) == nil)

        // 编辑自身时排除自己
        expect(AnnotationRules.validate(
            start: existing.start,
            end: existing.end,
            in: window,
            against: [existing],
            excluding: existing.id
        ) == nil)

        // 与已有记录重叠
        expectEqual(AnnotationRules.validate(
            start: date(2026, 12, 21, 21, 0),
            end: date(2026, 12, 21, 22, 0),
            in: window,
            against: [existing]
        ), .overlap(existing))

        // 首尾相接不算重叠
        expect(AnnotationRules.validate(
            start: existing.end,
            end: date(2026, 12, 22, 8, 0),
            in: window,
            against: [existing]
        ) == nil)

        // 起止时间非法
        expectEqual(AnnotationRules.validate(
            start: date(2026, 12, 21, 22, 0),
            end: date(2026, 12, 21, 22, 0),
            in: window,
            against: []
        ), .invalidRange)
        expectEqual(AnnotationRules.validate(
            start: date(2026, 12, 21, 22, 0),
            end: date(2026, 12, 21, 21, 0),
            in: window,
            against: []
        ), .invalidRange)

        // 超出睡眠日窗口
        expectEqual(AnnotationRules.validate(
            start: date(2026, 12, 21, 11, 0),
            end: date(2026, 12, 21, 13, 0),
            in: window,
            against: []
        ), .outsideWindow)
        expectEqual(AnnotationRules.validate(
            start: date(2026, 12, 21, 21, 0),
            end: date(2026, 12, 22, 12, 0, 1),
            in: window,
            against: []
        ), .outsideWindow)
        expectEqual(AnnotationRules.validate(
            start: window.end,
            end: window.end.addingTimeInterval(3600),
            in: window,
            against: []
        ), .outsideWindow)

        // 恰好结束在窗口末尾是合法的
        expect(AnnotationRules.validate(
            start: date(2026, 12, 22, 10, 0),
            end: window.end,
            in: window,
            against: []
        ) == nil)
    }

    func testEpisodeEditingRulesAndErrorMessages() {
        let window = SleepCalendar.window(containing: date(2026, 12, 21, 21, 0), calendar: cal)
        let night = SleepEpisode(start: date(2026, 12, 21, 21, 30), end: date(2026, 12, 22, 7, 10))

        // 边界钳制：不超出睡眠日，且起止至少相隔 1 秒
        expectEqual(AnnotationRules.clampedDate(for: .start, proposed: date(2026, 12, 21, 11, 0), in: night, window: window), window.start)
        expectEqual(AnnotationRules.clampedDate(for: .start, proposed: date(2026, 12, 22, 8, 0), in: night, window: window), night.end.addingTimeInterval(-1))
        expectEqual(AnnotationRules.clampedDate(for: .end, proposed: date(2026, 12, 22, 13, 0), in: night, window: window), window.end)
        expectEqual(AnnotationRules.clampedDate(for: .end, proposed: date(2026, 12, 21, 20, 0), in: night, window: window), night.start.addingTimeInterval(1))
        let moved = AnnotationRules.moving(night, edge: .start, to: date(2026, 12, 21, 20, 0), in: window)
        expectEqual(moved.start, date(2026, 12, 21, 20, 0))
        expectEqual(moved.end, night.end)

        // 空档计算（占用记录可以乱序、可以超出窗口）
        let nap = SleepEpisode(start: date(2026, 12, 21, 13, 0), end: date(2026, 12, 21, 14, 30))
        let early = SleepEpisode(start: date(2026, 12, 21, 11, 0), end: date(2026, 12, 21, 12, 30))
        let gaps = AnnotationRules.freeGaps(in: window, occupied: [night, nap, early])
        expectEqual(gaps.map(\.start), [date(2026, 12, 21, 12, 30), date(2026, 12, 21, 14, 30), date(2026, 12, 22, 7, 10)])
        expectEqual(gaps.map(\.end), [date(2026, 12, 21, 13, 0), date(2026, 12, 21, 21, 30), window.end])

        // 在指定时刻附近安排 30 分钟：落在空档内则就地开始；靠近空档末尾则截到空档末尾
        let inGap = AnnotationRules.suggestedPlacement(around: date(2026, 12, 21, 15, 0), in: window, occupied: [night, nap, early])
        expectEqual(inGap?.start, date(2026, 12, 21, 15, 0))
        expectEqual(inGap?.end, date(2026, 12, 21, 15, 30))
        let truncated = AnnotationRules.suggestedPlacement(around: date(2026, 12, 22, 11, 45), in: window, occupied: [night, nap, early])
        expectEqual(truncated?.start, date(2026, 12, 22, 11, 45))
        expectEqual(truncated?.end, window.end)
        // 指定时刻落在已被占用的时间段里：退回第一个可用空档
        let fallback = AnnotationRules.suggestedPlacement(around: date(2026, 12, 21, 13, 30), in: window, occupied: [night, nap, early])
        expectEqual(fallback?.start, date(2026, 12, 21, 12, 59))
        expectEqual(fallback?.end, date(2026, 12, 21, 13, 0))

        // 整天被占满时没有可用位置
        let full = SleepEpisode(start: window.start, end: window.end)
        expect(AnnotationRules.freeGaps(in: window, occupied: [full]).isEmpty)
        expect(AnnotationRules.suggestedPlacement(around: date(2026, 12, 21, 15, 0), in: window, occupied: [full]) == nil)

        // 错误提示文案集中在这里生成
        expectEqual(EpisodeValidationError.invalidRange.message(in: window, calendar: cal), "醒来时间必须晚于入睡时间")
        let overlapMessage = EpisodeValidationError.overlap(night).message(in: window, calendar: cal)
        expect(overlapMessage.contains("与已有记录重叠") && overlapMessage.contains("21:30") && overlapMessage.contains("次日 07:10"))
        let windowMessage = EpisodeValidationError.outsideWindow.message(in: window, calendar: cal)
        expect(windowMessage.contains("当前睡眠日") && windowMessage.contains("12:00") && windowMessage.contains("次日 12:00"))
    }

    func testWindowCurrentAndCrossesMidnight() {
        let window = SleepCalendar.window(containing: date(2026, 12, 21, 21, 0), calendar: cal)
        expect(window.isCurrent(now: date(2026, 12, 22, 7, 0)))
        expect(window.isCurrent(now: window.start))
        expect(!window.isCurrent(now: window.end))
        expect(!window.isCurrent(now: date(2026, 12, 21, 11, 59)))

        let night = SleepEpisode(start: date(2026, 12, 21, 21, 30), end: date(2026, 12, 22, 7, 10))
        let nap = SleepEpisode(start: date(2026, 12, 21, 13, 0), end: date(2026, 12, 21, 14, 30))
        expect(night.crossesMidnight(calendar: cal))
        expect(!nap.crossesMidnight(calendar: cal))

        // 同一段记录在 UTC 下不跨自然日，说明跨日判断使用的是传入的日历
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let utcNight = SleepEpisode(
            start: utc.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 13, minute: 30))!,
            end: utc.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 23, minute: 10))!
        )
        expect(!utcNight.crossesMidnight(calendar: utc))
        expect(utcNight.crossesMidnight(calendar: cal))
    }

    func testManualStartStorageAndClipRebuild() {
        let attrs = ClipFileAttributes(
            fileSize: 1_000,
            creationDate: nil,
            modificationDate: date(2026, 12, 21, 20, 10)
        )
        let clipURL = URL(fileURLWithPath: "/recordings/clipA.mp4")
        let cache: [String: ClipProbeCacheEntry] = [
            clipURL.path: ClipProbeCacheEntry(
                attributes: attrs,
                probe: ClipProbe(duration: 600, metadataDate: nil, width: 1920, height: 1080)
            ),
            "/recordings/20261222_010000.mp4": ClipProbeCacheEntry(
                attributes: ClipFileAttributes(fileSize: 2_000, creationDate: nil, modificationDate: date(2026, 12, 22, 1, 5)),
                probe: ClipProbe(duration: 300, metadataDate: nil, width: 1920, height: 1080)
            )
        ]

        var library = SleepLibrary(globalClipOffset: 300)
        library.setManualStart(effectiveStart: date(2026, 12, 21, 20, 7), forPath: clipURL.path)
        expectEqual(library.manualClipStarts[clipURL.path], date(2026, 12, 21, 20, 2), "手动校时应扣除整体偏移后存储")

        let clips = ClipScanner.clips(fromProbeCache: cache, library: library, now: now, calendar: cal)
        expectEqual(clips.count, 2)
        expectEqual(clips[0].path, clipURL.path)
        expectEqual(clips[0].start, date(2026, 12, 21, 20, 7))
        expectEqual(clips[0].startSource, .manual)
        expectEqual(clips[1].fileName, "20261222_010000.mp4")
        expectEqual(clips[1].start, date(2026, 12, 22, 1, 5), "文件名时间 01:00 叠加 +5 分钟偏移")
        expectEqual(clips[1].startSource, .filename)
    }

    func testActivityQuantileHelper() {
        expectEqual(ActivityMath.quantile(sorted: [], p: 0.5), 0)
        expectEqual(ActivityMath.quantile(sorted: [1, 2, 3, 4], p: 0), 1)
        expectEqual(ActivityMath.quantile(sorted: [1, 2, 3, 4], p: 1), 4)
        expectClose(ActivityMath.quantile(sorted: [1, 2, 3, 4], p: 0.5), 2.5)
        expectClose(ActivityMath.quantile(sorted: [1, 2, 3, 4], p: 0.35), 2.05)
    }

    func testLibraryUpsertAndRemove() {
        var library = SleepLibrary()
        let episode = SleepEpisode(start: date(2026, 12, 21, 21, 0), end: date(2026, 12, 21, 22, 0))
        library.upsert(episode)
        expectEqual(library.episodes.count, 1)
        expectEqual(library.episode(withID: episode.id), episode)

        var edited = episode
        edited.end = date(2026, 12, 21, 23, 0)
        library.upsert(edited)
        expectEqual(library.episodes.count, 1)
        expectEqual(library.episode(withID: episode.id)?.end, date(2026, 12, 21, 23, 0))

        library.removeEpisode(withID: episode.id)
        expect(library.episodes.isEmpty)
    }

    // MARK: - 时间轴与每日汇总

    func testDaySummaryAndTimelineMath() {
        let window = SleepCalendar.window(containing: date(2026, 12, 21, 21, 0), calendar: cal)
        let a = makeClip(path: "/a.mp4", start: date(2026, 12, 21, 20, 0), duration: 7_200)       // 20:00–22:00
        let b = makeClip(path: "/b.mp4", start: date(2026, 12, 21, 21, 0), duration: 7_200)       // 21:00–23:00
        let c = makeClip(path: "/c.mp4", start: date(2026, 12, 22, 6, 0), duration: 7_200)        // 06:00–08:00
        let d = makeClip(path: "/d.mp4", start: date(2026, 12, 22, 11, 0), duration: 3 * 3600)    // 11:00–14:00，被窗口截到 12:00
        let e = makeClip(path: "/e.mp4", start: date(2026, 12, 22, 12, 0), duration: 3_600)       // 属于下一个睡眠日
        let all = [d, c, b, a, e]

        let dayClips = TimelineMath.clips(in: window, from: all)
        expectEqual(dayClips.map(\.id), [a.id, b.id, c.id, d.id])

        let coverage = TimelineMath.mergedCoverage(clips: all, in: window)
        expectEqual(coverage.count, 3)
        expectEqual(coverage[0], DateInterval(start: date(2026, 12, 21, 20, 0), end: date(2026, 12, 21, 23, 0)))
        expectEqual(coverage[1], DateInterval(start: date(2026, 12, 22, 6, 0), end: date(2026, 12, 22, 8, 0)))
        expectEqual(coverage[2], DateInterval(start: date(2026, 12, 22, 11, 0), end: date(2026, 12, 22, 12, 0)))
        expectClose(TimelineMath.recordedDuration(clips: all, in: window), 6 * 3600)

        // 重叠片段取开始最早的
        expectEqual(TimelineMath.clip(containing: date(2026, 12, 21, 21, 0), in: [b, a])?.id, a.id)
        expect(TimelineMath.clip(containing: date(2026, 12, 21, 23, 0), in: all) == nil)
        expectEqual(TimelineMath.nextClip(atOrAfter: date(2026, 12, 21, 23, 0), in: all, window: window)?.id, c.id)
        expectEqual(TimelineMath.nextClip(atOrAfter: date(2026, 12, 22, 9, 0), in: all, window: window)?.id, d.id)
        expect(TimelineMath.nextClip(atOrAfter: date(2026, 12, 22, 11, 30), in: all, window: window) == nil)

        let night = SleepEpisode(start: date(2026, 12, 21, 21, 30), end: date(2026, 12, 22, 7, 10))
        let nap = SleepEpisode(start: date(2026, 12, 21, 13, 0), end: date(2026, 12, 21, 14, 30))
        let nextDay = SleepEpisode(start: date(2026, 12, 22, 13, 0), end: date(2026, 12, 22, 14, 0))
        let summary = DaySummary.make(window: window, clips: all, episodes: [night, nextDay, nap])
        expectEqual(summary.episodes.map(\.id), [nap.id, night.id])
        expectClose(summary.totalDuration, 5_400 + 34_800)
        expectEqual(summary.earliestBedtime, nap.start)
        expectEqual(summary.latestWakeTime, night.end)
        expectClose(summary.recordedDuration, 6 * 3600)
        expect(summary.hasRecordings)
        expect(summary.isAnnotated)
    }

    // MARK: - 文本格式化

    func testSleepFormat() {
        expectEqual(SleepFormat.duration(0), "0秒")
        expectEqual(SleepFormat.duration(12), "12秒")
        expectEqual(SleepFormat.duration(45 * 60), "45分钟")
        expectEqual(SleepFormat.duration(3_599), "59分钟")
        expectEqual(SleepFormat.duration(9 * 3600), "9小时")
        expectEqual(SleepFormat.duration(9 * 3600 + 37 * 60 + 20), "9小时37分")

        expectEqual(SleepFormat.clock(date(2026, 12, 21, 7, 5, 9)), "07:05:09")
        expectEqual(SleepFormat.shortClock(date(2026, 12, 21, 21, 35, 59)), "21:35")

        let window = SleepCalendar.window(containing: date(2026, 12, 21, 21, 0), calendar: cal)
        expectEqual(SleepFormat.dayTitle(window, calendar: cal), "12月21日 周一")
        expectEqual(SleepFormat.windowRange(window, calendar: cal), "12月21日 12:00 – 12月22日 12:00")
        expectEqual(SleepFormat.dayAwareTime(date(2026, 12, 21, 21, 35), in: window, calendar: cal), "21:35")
        expectEqual(SleepFormat.dayAwareTime(date(2026, 12, 22, 7, 12, 5), in: window, calendar: cal, withSeconds: true), "次日 07:12:05")
        expectEqual(SleepFormat.dayAwareTime(date(2026, 12, 22, 12, 0), in: window, calendar: cal), "次日 12:00")
        expectEqual(SleepFormat.dayAwareTime(date(2026, 12, 23, 1, 0), in: window, calendar: cal), "12/23 01:00")
        expectEqual(SleepFormat.fullDateTime(date(2026, 12, 22, 7, 12, 5), calendar: cal), "2026-12-22 07:12:05")
        expectEqual(SleepFormat.dateKey(date(2026, 12, 22, 7, 12, 5), calendar: cal), "2026-12-22")
        expectEqual(SleepFormat.clipDuration(3_600 + 125), "1小时02分")
        expectEqual(SleepFormat.clipDuration(125), "2分05秒")
        expectEqual(SleepFormat.clipDuration(42), "42秒")
    }

    // MARK: - CSV 导出

    func testCSVExport() {
        let nap = SleepEpisode(start: date(2026, 12, 21, 13, 0), end: date(2026, 12, 21, 14, 30))
        let night = SleepEpisode(start: date(2026, 12, 21, 21, 30), end: date(2026, 12, 22, 7, 10))
        let nextNight = SleepEpisode(start: date(2026, 12, 22, 22, 0), end: date(2026, 12, 23, 6, 30))
        let csv = SleepCSVExporter.makeCSV(episodes: [night, nextNight, nap], calendar: cal)
        expect(csv.hasPrefix("\u{FEFF}"), "CSV 应带 UTF-8 BOM")

        let lines = csv.dropFirst().split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        expectEqual(lines[0], "每日汇总")
        expectEqual(lines[1], "睡眠日,睡眠段数,总睡眠时长（分钟）,总睡眠时长,最早入睡,最晚醒来")
        expectEqual(lines[2], "2026-12-21,2,670.0,11小时10分,2026-12-21 13:00:00,2026-12-22 07:10:00")
        expectEqual(lines[3], "2026-12-22,1,510.0,8小时30分,2026-12-22 22:00:00,2026-12-23 06:30:00")
        expectEqual(lines[4], "")
        expectEqual(lines[5], "睡眠明细")
        expectEqual(lines[6], "睡眠日,入睡时间,醒来时间,是否跨自然日,睡眠时长（分钟）,睡眠时长")
        expectEqual(lines[7], "2026-12-21,2026-12-21 13:00:00,2026-12-21 14:30:00,否,90.0,1小时30分")
        expectEqual(lines[8], "2026-12-21,2026-12-21 21:30:00,2026-12-22 07:10:00,是,580.0,9小时40分")
        expectEqual(lines[9], "2026-12-22,2026-12-22 22:00:00,2026-12-23 06:30:00,是,510.0,8小时30分")
    }

    // MARK: - 资料库持久化

    func testLibraryStoreRoundTrip() {
        let dir = makeTempDirectory("store")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SleepLibraryStore(directory: dir)

        expectEqual(store.load(), SleepLibrary())

        let library = SleepLibrary(
            folderPath: "/Users/test/recordings",
            globalClipOffset: -60,
            manualClipStarts: ["/a.mp4": date(2026, 12, 21, 20, 0)],
            episodes: [SleepEpisode(start: date(2026, 12, 21, 21, 30), end: date(2026, 12, 22, 7, 10))]
        )
        do {
            try store.save(library)
        } catch {
            expect(false, "保存失败：\(error)")
        }
        let loaded = store.load()
        expectEqual(loaded, library)
        expectEqual(loaded.folderURL?.path, "/Users/test/recordings")

        // 文件损坏时安全回退为空资料库
        do {
            try Data("not-json".utf8).write(to: store.fileURL)
        } catch {
            expect(false, "写入损坏文件失败")
        }
        expectEqual(store.load(), SleepLibrary())
    }

    // MARK: - 运动强度

    func testActivityMath() {
        var frameA = [UInt8](repeating: 50, count: 64)
        for index in 0..<8 { frameA[index] = 180 }

        let vector = ActivityMath.normalizedVector(fromGray: frameA)
        expectClose(Double(vector.reduce(0, +)) / Double(vector.count), 0, accuracy: 0.0001)

        // 完全相同的帧
        expectClose(ActivityMath.motionScore(previousGray: frameA, currentGray: frameA), 0, accuracy: 0.0001)

        // 整帧变亮：零均值后应完全抵消
        let brighter = frameA.map { UInt8(min(255, Int($0) + 30)) }
        expectClose(ActivityMath.motionScore(previousGray: frameA, currentGray: brighter), 0, accuracy: 0.0001)

        // 亮块移动
        var moved = [UInt8](repeating: 50, count: 64)
        for index in 8..<16 { moved[index] = 180 }
        expectClose(ActivityMath.motionScore(previousGray: frameA, currentGray: moved), 32.5 / 48.0, accuracy: 0.001)

        // 均匀画面
        let flat = ActivityMath.normalizedVector(fromGray: [UInt8](repeating: 100, count: 12))
        expect(flat.allSatisfy { $0 == 0 })

        // 分数被限制在 0...1
        var halfBlackHalfWhite = [UInt8](repeating: 0, count: 64)
        for index in 0..<32 { halfBlackHalfWhite[index] = 255 }
        let inverted = halfBlackHalfWhite.reversed().map { $0 }
        let extreme = ActivityMath.motionScore(previousGray: halfBlackHalfWhite, currentGray: Array(inverted))
        expect(extreme > 0.9 && extreme <= 1.0, "极端差异得分应在 0.9...1 之间，实际 \(extreme)")
    }

    // MARK: - 安静候选段

    func testQuietSegmentDetectorFindsLongQuietRun() {
        let base = date(2026, 12, 21, 21, 0)
        // 两小时，每 5 秒采样：前 20 分钟活跃，中间 60 分钟安静（第 50 分钟有一次短暂翻身），最后 40 分钟活跃
        let activity = makeActivity(start: base, count: 1_440) { index in
            if index == 600 { return 0.7 }
            return (index >= 240 && index < 960) ? 0.02 : 0.5
        }
        let candidates = QuietSegmentDetector.detect(activity: activity, sampleInterval: 5, minDuration: 15 * 60)
        expectEqual(candidates.count, 1)
        if let first = candidates.first {
            // 中值滤波会滤掉短暂翻身，边界与真实安静区间对齐（±5 秒）
            expectEqual(first.start, base.addingTimeInterval(240 * 5))
            expectEqual(first.end, base.addingTimeInterval(960 * 5))
        }
    }

    func testQuietSegmentDetectorIgnoresShortQuietPeriodsAndActiveVideo() {
        let base = date(2026, 12, 21, 21, 0)
        let short = makeActivity(start: base, count: 600) { index in
            (index >= 100 && index < 220) ? 0.02 : 0.5
        }
        expect(QuietSegmentDetector.detect(activity: short, minDuration: 15 * 60).isEmpty, "10 分钟安静不足以成为候选")

        let active = makeActivity(start: base, count: 600) { _ in 0.45 }
        expect(QuietSegmentDetector.detect(activity: active, minDuration: 15 * 60).isEmpty)
    }

    func testQuietSegmentDetectorSplitsOnRecordingGapsAndClampsToCoverage() {
        let base = date(2026, 12, 21, 21, 0)
        let first = makeActivity(start: base, count: 480) { _ in 0.02 }                       // 40 分钟
        let secondStart = base.addingTimeInterval((40 + 30) * 60)
        let second = makeActivity(start: secondStart, count: 480) { _ in 0.02 }              // 中间缺 30 分钟录像
        let candidates = QuietSegmentDetector.detect(activity: first + second, minDuration: 15 * 60)
        expectEqual(candidates.count, 2)
        if candidates.count == 2 {
            expectEqual(candidates[0].start, base)
            expectEqual(candidates[0].end, base.addingTimeInterval(40 * 60))
            expectEqual(candidates[1].start, secondStart)
            expectEqual(candidates[1].end, secondStart.addingTimeInterval(40 * 60))
        }

        let allQuiet = makeActivity(start: base, count: 720) { _ in 0.02 }                   // 1 小时
        let coverage = [DateInterval(start: base, end: base.addingTimeInterval(50 * 60))]
        let clamped = QuietSegmentDetector.detect(activity: allQuiet, minDuration: 15 * 60, coverage: coverage)
        expectEqual(clamped.count, 1)
        expectEqual(clamped.first?.start, base)
        expectEqual(clamped.first?.end, base.addingTimeInterval(50 * 60))
    }

    func testQuietSegmentDetectorBridgesBriefMovements() {
        let base = date(2026, 12, 21, 21, 0)
        // 前 20 分钟活跃；之后 80 分钟安静，但每 10 分钟有一次 60 秒的翻身（如陪睡的大人）
        let activity = makeActivity(start: base, count: 1_200) { index in
            if index < 240 { return 0.5 }
            let local = index - 240
            return (local % 120 < 12) ? 0.6 : 0.02
        }
        let candidates = QuietSegmentDetector.detect(activity: activity, sampleInterval: 5, minDuration: 15 * 60)
        expectEqual(candidates.count, 1, "短暂动作不应把安静段切碎")
        if let first = candidates.first {
            expectClose(first.start.timeIntervalSince(base), 252 * 5, accuracy: 15)
            expectClose(first.end.timeIntervalSince(base), 1_200 * 5, accuracy: 15)
        }
    }

    func testQuietSegmentDetectorRejectsContinuouslyActiveVideo() {
        let base = date(2026, 12, 21, 21, 0)
        // 活动量一直在 0.2–0.35 波动，没有真正的安静时段
        let varied = makeActivity(start: base, count: 480) { index in
            0.2 + 0.15 * Double(index % 10) / 9.0
        }
        expect(QuietSegmentDetector.detect(activity: varied, minDuration: 15 * 60).isEmpty)
    }

    func testActivityTimelineAndAnalysisValidity() {
        let window = SleepCalendar.window(containing: date(2026, 12, 21, 21, 0), calendar: cal)
        let clip = makeClip(path: "/x.mp4", start: date(2026, 12, 21, 21, 0), duration: 60)
        let analysis = ClipAnalysis(
            duration: 60,
            fileSize: 1_000,
            modificationTime: clip.modificationDate.timeIntervalSince1970,
            samples: [
                ActivitySample(offset: 0, score: 0),
                ActivitySample(offset: 10, score: 0.3),
                ActivitySample(offset: 55, score: 0.4)
            ]
        )
        let timed = ActivityTimeline.timedActivity(for: [clip], in: window, analyses: [clip.path: analysis])
        expectEqual(timed.count, 3)
        expectEqual(timed[1], TimedActivity(time: date(2026, 12, 21, 21, 0, 10), score: 0.3))

        expect(analysis.isValid(for: clip))
        let changed = ClipInfo(
            path: clip.path,
            fileName: clip.fileName,
            start: clip.start,
            detectedStart: clip.detectedStart,
            startSource: .filename,
            duration: clip.duration,
            fileSize: 2_000,
            modificationDate: clip.modificationDate
        )
        expect(!analysis.isValid(for: changed), "文件大小变化后缓存应失效")
        expect(!analysis.isValid(for: clip, sampleInterval: 10), "采样间隔不同缓存应失效")
    }

    // MARK: - 文件夹扫描与片段生成

    func testClipScannerFileDiscoveryAndMakeClip() {
        let dir = makeTempDirectory("scanner")
        defer { try? FileManager.default.removeItem(at: dir) }
        let fm = FileManager.default
        try? fm.createDirectory(at: dir.appendingPathComponent("sub"), withIntermediateDirectories: true)
        for name in ["a.mp4", "sub/b.MOV", "c.m4v", "note.txt", ".hidden.mp4", "d.mkv"] {
            fm.createFile(atPath: dir.appendingPathComponent(name).path, contents: Data([0, 1, 2]))
        }

        let urls = ClipScanner.videoFileURLs(in: dir)
        expectEqual(Set(urls.map(\.lastPathComponent)), ["a.mp4", "b.MOV", "c.m4v"])

        let url = dir.appendingPathComponent("20261221_213500.mp4")
        let attributes = ClipFileAttributes(
            fileSize: 12_345,
            creationDate: date(2026, 12, 21, 22, 0),
            modificationDate: date(2026, 12, 21, 22, 0)
        )
        let probe = ClipProbe(
            duration: 600,
            metadataDate: date(2026, 12, 20, 20, 0),
            width: 2_304,
            height: 1_296
        )
        let library = SleepLibrary()
        let clip = ClipScanner.makeClip(url: url, attributes: attributes, probe: probe, library: library, now: now, calendar: cal)
        expectEqual(clip.start, date(2026, 12, 21, 21, 35, 0))
        expectEqual(clip.detectedStart, clip.start)
        expectEqual(clip.startSource, .filename)
        expectEqual(clip.duration, 600)
        expectEqual(clip.end, date(2026, 12, 21, 21, 45, 0))
        expectEqual(clip.width, 2_304)
        expectEqual(clip.height, 1_296)
        expectEqual(clip.fileName, "20261221_213500.mp4")

        // 手动校时 + 整体偏移
        var adjusted = SleepLibrary()
        adjusted.manualClipStarts[url.path] = date(2026, 12, 21, 20, 0)
        adjusted.globalClipOffset = 300
        let manualClip = ClipScanner.makeClip(url: url, attributes: attributes, probe: probe, library: adjusted, now: now, calendar: cal)
        expectEqual(manualClip.start, date(2026, 12, 21, 20, 5, 0))
        expectEqual(manualClip.detectedStart, date(2026, 12, 21, 21, 35, 0), "detectedStart 不受校时影响")
        expectEqual(manualClip.startSource, .manual)
    }
}

extension SleepCoreTests {
    @MainActor
    func runAllTests() -> (passed: Int, failed: Int) {
        let cases: [(String, () -> Void)] = [
            ("文件名时间识别（含米家 NAS 命名）", testClipTimeResolverFileNames),
            ("时间来源优先级与整体偏移", testClipTimeResolverPrecedenceAndOffsets),
            ("合理时间范围校验", testPlausibilityWindow),
            ("睡眠日窗口（12:00–次日 12:00）", testSleepDayWindow),
            ("需要展示的睡眠日列表", testAllSleepWindows),
            ("睡眠记录校验（范围 / 重叠）", testEpisodeValidation),
            ("边界拖动、空档计算与错误文案", testEpisodeEditingRulesAndErrorMessages),
            ("当前睡眠日判断与跨自然日", testWindowCurrentAndCrossesMidnight),
            ("手动校时存储与缓存重建片段", testManualStartStorageAndClipRebuild),
            ("共享分位数辅助函数", testActivityQuantileHelper),
            ("资料库记录增删改", testLibraryUpsertAndRemove),
            ("时间轴合并与每日汇总", testDaySummaryAndTimelineMath),
            ("时长与时间格式化", testSleepFormat),
            ("CSV 导出", testCSVExport),
            ("资料库 JSON 持久化", testLibraryStoreRoundTrip),
            ("运动强度计算（亮度不变性）", testActivityMath),
            ("安静候选段：长安静段识别", testQuietSegmentDetectorFindsLongQuietRun),
            ("安静候选段：过滤短暂安静与活跃视频", testQuietSegmentDetectorIgnoresShortQuietPeriodsAndActiveVideo),
            ("安静候选段：录像空缺与覆盖裁剪", testQuietSegmentDetectorSplitsOnRecordingGapsAndClampsToCoverage),
            ("安静候选段：桥接安静段内的短暂动作", testQuietSegmentDetectorBridgesBriefMovements),
            ("安静候选段：持续活跃视频不给候选", testQuietSegmentDetectorRejectsContinuouslyActiveVideo),
            ("活动时间轴映射与缓存失效", testActivityTimelineAndAnalysisValidity),
            ("录像文件夹扫描与片段生成", testClipScannerFileDiscoveryAndMakeClip)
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
