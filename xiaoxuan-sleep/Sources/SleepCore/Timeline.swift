import Foundation

/// 录像片段与睡眠日窗口之间的时间轴运算。
public enum TimelineMath {
    /// 与窗口有交集的片段，按开始时间排序。
    public static func clips(in window: SleepDayWindow, from clips: [ClipInfo]) -> [ClipInfo] {
        clips
            .filter { effectiveRange(of: $0, in: window) != nil }
            .sorted { $0.start < $1.start }
    }

    /// 片段落在窗口内的有效范围。
    public static func effectiveRange(of clip: ClipInfo, in window: SleepDayWindow) -> DateInterval? {
        let start = max(clip.start, window.start)
        let end = min(clip.end, window.end)
        guard end > start else { return nil }
        return DateInterval(start: start, end: end)
    }

    /// 合并后的录像覆盖区间（去掉重叠，保留空隙）。
    public static func mergedCoverage(clips: [ClipInfo], in window: SleepDayWindow) -> [DateInterval] {
        let ranges = clips
            .compactMap { effectiveRange(of: $0, in: window) }
            .sorted { $0.start < $1.start }
        var merged: [DateInterval] = []
        for range in ranges {
            if let last = merged.last, range.start <= last.end.addingTimeInterval(0.5) {
                merged[merged.count - 1] = DateInterval(start: last.start, end: max(last.end, range.end))
            } else {
                merged.append(range)
            }
        }
        return merged
    }

    public static func recordedDuration(clips: [ClipInfo], in window: SleepDayWindow) -> TimeInterval {
        mergedCoverage(clips: clips, in: window).reduce(0) { $0 + $1.duration }
    }

    /// 包含该时刻的片段（多个片段重叠时取开始最早的）。
    public static func clip(containing date: Date, in clips: [ClipInfo]) -> ClipInfo? {
        clips
            .sorted { $0.start < $1.start }
            .first { date >= $0.start && date < $0.end }
    }

    /// 时刻之后（含时刻本身）最近开始的有效片段。
    public static func nextClip(atOrAfter date: Date, in clips: [ClipInfo], window: SleepDayWindow) -> ClipInfo? {
        clips
            .compactMap { clip -> (ClipInfo, DateInterval)? in
                guard let range = effectiveRange(of: clip, in: window) else { return nil }
                return (clip, range)
            }
            .filter { $0.1.start >= date.addingTimeInterval(-0.5) }
            .sorted { $0.1.start < $1.0.start }
            .first?
            .0
    }
}

/// 一个睡眠日的汇总信息。
public struct DaySummary: Equatable, Sendable {
    public let window: SleepDayWindow
    /// 入睡时间落在该睡眠日内的记录，按入睡时间排序。
    public let episodes: [SleepEpisode]
    public let coverage: [DateInterval]
    public let recordedDuration: TimeInterval

    public var totalDuration: TimeInterval {
        AnnotationRules.totalDuration(of: episodes)
    }

    public var isAnnotated: Bool {
        !episodes.isEmpty
    }

    public var hasRecordings: Bool {
        recordedDuration > 0.5
    }

    public static func make(window: SleepDayWindow, clips: [ClipInfo], episodes: [SleepEpisode]) -> DaySummary {
        let coverage = TimelineMath.mergedCoverage(clips: clips, in: window)
        return DaySummary(
            window: window,
            episodes: AnnotationRules.episodes(in: window, from: episodes),
            coverage: coverage,
            recordedDuration: coverage.reduce(0) { $0 + $1.duration }
        )
    }

    /// 最早入睡与最晚醒来（均在当日记录中）。
    public var earliestBedtime: Date? {
        episodes.map(\.start).min()
    }

    public var latestWakeTime: Date? {
        episodes.map(\.end).max()
    }
}
