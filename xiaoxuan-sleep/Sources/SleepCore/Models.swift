import Foundation

// MARK: - 睡眠记录

/// 一段由用户手动标注的睡眠：从 `start` 入睡到 `end` 醒来。
public struct SleepEpisode: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var start: Date
    public var end: Date
    public var note: String?

    public init(id: UUID = UUID(), start: Date, end: Date, note: String? = nil) {
        self.id = id
        self.start = start
        self.end = end
        self.note = note
    }

    public var duration: TimeInterval {
        max(0, end.timeIntervalSince(start))
    }

    /// 入睡和醒来是否落在不同的自然日（基于指定日历 / 时区）。
    public func crossesMidnight(calendar: Calendar = .current) -> Bool {
        !calendar.isDate(start, inSameDayAs: end)
    }
}

/// 录像片段开始时间的来源。
public enum ClipStartSource: String, Codable, Sendable {
    case filename
    case metadata
    case fileSystem
    case manual

    public var displayName: String {
        switch self {
        case .filename: return "文件名"
        case .metadata: return "视频元数据"
        case .fileSystem: return "文件时间（估计）"
        case .manual: return "手动校时"
        }
    }

}

/// 一条本地录像片段及其在真实时间轴上的位置。
public struct ClipInfo: Codable, Identifiable, Hashable, Sendable {
    public var id: String { path }
    public let path: String
    public let fileName: String
    /// 生效的开始时间：已应用手动校时和整体偏移。
    public var start: Date
    /// 仅根据文件名 / 元数据 / 文件时间识别出的开始时间（未应用偏移）。
    public let detectedStart: Date
    public var startSource: ClipStartSource
    public let duration: TimeInterval
    public let fileSize: Int64
    public let modificationDate: Date
    public let width: Int?
    public let height: Int?

    public init(
        path: String,
        fileName: String,
        start: Date,
        detectedStart: Date,
        startSource: ClipStartSource,
        duration: TimeInterval,
        fileSize: Int64,
        modificationDate: Date,
        width: Int? = nil,
        height: Int? = nil
    ) {
        self.path = path
        self.fileName = fileName
        self.start = start
        self.detectedStart = detectedStart
        self.startSource = startSource
        self.duration = duration
        self.fileSize = fileSize
        self.modificationDate = modificationDate
        self.width = width
        self.height = height
    }

    public var end: Date {
        start.addingTimeInterval(duration)
    }

    public var url: URL {
        URL(fileURLWithPath: path)
    }
}

// MARK: - 本地资料库（持久化）

/// 持久化到本机的全部数据：录像文件夹、校时设置和手动标注的睡眠记录。
public struct SleepLibrary: Codable, Equatable, Sendable {
    public var folderPath: String?
    /// 所有录像片段整体的时间偏移（秒），用于修正摄像头时钟偏差。
    public var globalClipOffset: TimeInterval
    /// 按文件路径记录的手动开始时间（应用整体偏移之前的值）。
    public var manualClipStarts: [String: Date]
    public var episodes: [SleepEpisode]
    public var schemaVersion: Int

    public init(
        folderPath: String? = nil,
        globalClipOffset: TimeInterval = 0,
        manualClipStarts: [String: Date] = [:],
        episodes: [SleepEpisode] = [],
        schemaVersion: Int = 1
    ) {
        self.folderPath = folderPath
        self.globalClipOffset = globalClipOffset
        self.manualClipStarts = manualClipStarts
        self.episodes = episodes
        self.schemaVersion = schemaVersion
    }

    public var folderURL: URL? {
        folderPath.map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    public func episode(withID id: UUID) -> SleepEpisode? {
        episodes.first { $0.id == id }
    }

    public mutating func upsert(_ episode: SleepEpisode) {
        if let index = episodes.firstIndex(where: { $0.id == episode.id }) {
            episodes[index] = episode
        } else {
            episodes.append(episode)
        }
        episodes.sort { $0.start < $1.start }
    }

    public mutating func removeEpisode(withID id: UUID) {
        episodes.removeAll { $0.id == id }
    }

    /// 保存某段录像的手动开始时间（传入界面显示的生效时间，自动扣除整体偏移）。
    public mutating func setManualStart(effectiveStart: Date, forPath path: String) {
        manualClipStarts[path] = effectiveStart.addingTimeInterval(-globalClipOffset)
    }
}

// MARK: - 标注校验

public enum EpisodeValidationError: Error, Equatable, Sendable {
    case invalidRange
    case outsideWindow
    case overlap(SleepEpisode)

    /// 面向用户的提示文案。
    public func message(in window: SleepDayWindow, calendar: Calendar = .current) -> String {
        switch self {
        case .invalidRange:
            return "醒来时间必须晚于入睡时间"
        case .outsideWindow:
            return "时间需要位于当前睡眠日（\(SleepFormat.shortClock(window.start, calendar: calendar)) → 次日 \(SleepFormat.shortClock(window.end, calendar: calendar))）内"
        case .overlap(let other):
            return "与已有记录重叠：\(SleepFormat.dayAwareTime(other.start, in: window, calendar: calendar)) → \(SleepFormat.dayAwareTime(other.end, in: window, calendar: calendar))"
        }
    }
}

/// 一段睡眠记录的某一条边界（入睡或醒来）。
public enum EpisodeEdge: Sendable {
    case start
    case end
}

public enum AnnotationRules {
    /// 校验一段准备新增或修改的睡眠记录。`excluding` 用于编辑已有记录时排除自身。
    public static func validate(
        start: Date,
        end: Date,
        in window: SleepDayWindow,
        against episodes: [SleepEpisode],
        excluding id: UUID? = nil
    ) -> EpisodeValidationError? {
        guard end > start else { return .invalidRange }
        guard start >= window.start, start < window.end, end <= window.end else {
            return .outsideWindow
        }
        for other in episodes where other.id != id {
            if start < other.end && end > other.start {
                return .overlap(other)
            }
        }
        return nil
    }

    /// 取出睡眠日开始时间落在指定睡眠日内的记录，按入睡时间排序。
    public static func episodes(in window: SleepDayWindow, from episodes: [SleepEpisode]) -> [SleepEpisode] {
        episodes
            .filter { window.contains($0.start) }
            .sorted { $0.start < $1.start }
    }

    public static func totalDuration(of episodes: [SleepEpisode]) -> TimeInterval {
        episodes.reduce(0) { $0 + $1.duration }
    }

    /// 把拖动的边界限制在睡眠日窗口内，并保证一段记录至少 1 秒。
    public static func clampedDate(
        for edge: EpisodeEdge,
        proposed: Date,
        in episode: SleepEpisode,
        window: SleepDayWindow
    ) -> Date {
        switch edge {
        case .start:
            return min(max(proposed, window.start), episode.end.addingTimeInterval(-1))
        case .end:
            return max(min(proposed, window.end), episode.start.addingTimeInterval(1))
        }
    }

    /// 返回移动某一条边之后的新记录（尚未做重叠校验）。
    public static func moving(
        _ episode: SleepEpisode,
        edge: EpisodeEdge,
        to proposed: Date,
        in window: SleepDayWindow
    ) -> SleepEpisode {
        let clamped = clampedDate(for: edge, proposed: proposed, in: episode, window: window)
        var updated = episode
        switch edge {
        case .start: updated.start = clamped
        case .end: updated.end = clamped
        }
        return updated
    }

    /// 睡眠日内未被任何记录占用的空档，按时间排序。
    public static func freeGaps(in window: SleepDayWindow, occupied: [SleepEpisode]) -> [DateInterval] {
        let relevant = occupied
            .filter { $0.end > window.start && $0.start < window.end }
            .sorted { $0.start < $1.start }
        var gaps: [DateInterval] = []
        var cursor = window.start
        for episode in relevant {
            let start = max(episode.start, window.start)
            let end = min(episode.end, window.end)
            if start > cursor {
                gaps.append(DateInterval(start: cursor, end: start))
            }
            cursor = max(cursor, end)
        }
        if cursor < window.end {
            gaps.append(DateInterval(start: cursor, end: window.end))
        }
        return gaps
    }

    /// 在空档里为一段新记录找位置：优先放在 `preferred` 附近且其后至少还剩 `minimumGap` 秒的空档，
    /// 否则放到第一个足够长的空档里；长度不超过 `duration`。
    public static func suggestedPlacement(
        around preferred: Date,
        duration: TimeInterval = 30 * 60,
        in window: SleepDayWindow,
        occupied: [SleepEpisode],
        minimumGap: TimeInterval = 60
    ) -> DateInterval? {
        let gaps = freeGaps(in: window, occupied: occupied)
        let anchor = window.clamped(preferred)
        let containing = gaps.first { anchor >= $0.start && $0.end.timeIntervalSince(anchor) >= minimumGap }
        guard let gap = containing ?? gaps.first(where: { $0.duration >= minimumGap }) else { return nil }
        let start = min(max(anchor, gap.start), gap.end.addingTimeInterval(-minimumGap))
        let end = min(start.addingTimeInterval(duration), gap.end)
        return DateInterval(start: start, end: end)
    }
}
