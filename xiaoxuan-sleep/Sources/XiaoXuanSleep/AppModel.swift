import AppKit
import Combine
import Foundation
import SleepCore
import UniformTypeIdentifiers

struct Notice: Identifiable, Equatable {
    enum Style: Equatable {
        case info
        case success
        case error
    }

    let id = UUID()
    let text: String
    let style: Style
}

/// 当前选中睡眠日的活动时间轴数据（只在录像、分析结果或日期变化时重算，不随播放头刷新）。
struct DayTimelineData: Equatable {
    let window: SleepDayWindow
    let coverage: [DateInterval]
    let timedActivity: [TimedActivity]
    let quietSegments: [DateInterval]
    let hasPendingAnalysis: Bool
    /// 活动柱相对显示用的 10% / 97% 分位基准。
    let displayBaseline: Double
    let displayTop: Double
    /// 时间轴坐标轴的 9 个刻度标签（每 3 小时一个）。
    let axisLabels: [String]

    static func empty(for window: SleepDayWindow) -> DayTimelineData {
        DayTimelineData(
            window: window,
            coverage: [],
            timedActivity: [],
            quietSegments: [],
            hasPendingAnalysis: false,
            displayBaseline: 0,
            displayTop: 0,
            axisLabels: axisLabels(for: window)
        )
    }

    static func axisLabels(for window: SleepDayWindow) -> [String] {
        (0...8).map { SleepFormat.shortClock(window.date(atFraction: Double($0) / 8)) }
    }
}

@MainActor
final class AppModel: ObservableObject {
    let playback = PlaybackController()
    let store: SleepLibraryStore
    let analyzer: ActivityAnalyzer

    @Published private(set) var library: SleepLibrary
    @Published private(set) var clips: [ClipInfo] = []
    @Published private(set) var scanIssues: [ClipScanIssue] = []
    @Published private(set) var isScanning = false
    @Published private(set) var lastScanDate: Date?
    @Published private(set) var analyses: [String: ClipAnalysis] = [:]
    @Published private(set) var analyzingClipIDs: Set<String> = []
    @Published private(set) var analysisProgress: [String: Double] = [:]
    @Published private(set) var failedAnalysisPaths: Set<String> = []
    @Published private(set) var timelineData: DayTimelineData
    /// 所有需要展示的睡眠日及其汇总（倒序），随录像或记录变化而更新。
    @Published private(set) var dayOverviews: [DaySummary] = []

    @Published var selectedDayStart: Date
    @Published var selectedEpisodeID: UUID?
    @Published private(set) var pendingSleepStart: Date?
    @Published var notice: Notice?
    @Published var showCalibrationSheet = false
    @Published private(set) var hasStarted = false

    private var probeCache: [String: ClipProbeCacheEntry] = [:]
    private var pendingAnalysisPaths: [String] = []
    private var analysisWorkerRunning = false
    private var refreshTimer: Timer?
    private var noticeTask: Task<Void, Never>?

    // MARK: - 初始化

    init(store: SleepLibraryStore = SleepLibraryStore(), cacheDirectory: URL? = nil) {
        self.store = store
        self.library = store.load()
        let cacheDir = cacheDirectory ?? SleepLibraryStore.defaultDirectory().appendingPathComponent("analysis", isDirectory: true)
        self.analyzer = ActivityAnalyzer(cacheDirectory: cacheDir)

        let window = SleepCalendar.window(containing: Date())
        self.selectedDayStart = window.start
        self.timelineData = .empty(for: window)
        rebuildDayOverviews()
        configurePlaybackForSelectedDay()
    }

    /// 应用启动后调用一次：扫描文件夹、启动定时刷新。
    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        loadCachedAnalysesForSelectedDay()
        configurePlaybackForSelectedDay()
        rebuildTimelineData()
        if library.folderURL != nil {
            Task { await rescan(showSpinner: false) }
        }
        startRefreshTimer()
    }

    // MARK: - 派生状态

    var selectedWindow: SleepDayWindow {
        SleepCalendar.window(forDayOf: selectedDayStart)
    }

    var selectedDayClips: [ClipInfo] {
        TimelineMath.clips(in: selectedWindow, from: clips)
    }

    var dayEpisodes: [SleepEpisode] {
        AnnotationRules.episodes(in: selectedWindow, from: library.episodes)
    }

    var selectedEpisode: SleepEpisode? {
        selectedEpisodeID.flatMap { library.episode(withID: $0) }
    }

    func summary(for window: SleepDayWindow) -> DaySummary {
        if let cached = dayOverviews.first(where: { $0.window.start == window.start }) {
            return cached
        }
        return DaySummary.make(window: window, clips: clips, episodes: library.episodes)
    }

    private func rebuildDayOverviews() {
        let windows = SleepCalendar.allWindows(clips: clips, episodes: library.episodes, now: Date())
        let summaries = windows.map { DaySummary.make(window: $0, clips: clips, episodes: library.episodes) }
        if summaries != dayOverviews {
            dayOverviews = summaries
        }
    }

    var hasFolder: Bool {
        library.folderPath != nil
    }

    var folderExists: Bool {
        guard let url = library.folderURL else { return false }
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    /// 已分析完（成功或失败）的片段数 / 当天需要分析的片段总数。
    var selectedAnalysisDone: Int {
        selectedDayClips.filter { analyses[$0.path] != nil || failedAnalysisPaths.contains($0.path) }.count
    }

    var selectedAnalysisTotal: Int {
        selectedDayClips.count
    }

    var selectedAnalysisCurrentProgress: Double {
        guard let path = selectedDayClips.first(where: { analyzingClipIDs.contains($0.path) })?.path else { return 0 }
        return analysisProgress[path] ?? 0
    }

    var isAnalyzingSelectedDay: Bool {
        selectedDayClips.contains { analyzingClipIDs.contains($0.path) }
    }

    // MARK: - 文件夹与扫描

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = "选择此文件夹"
        panel.message = "选择存放米家录像的文件夹（NAS 自动转存目录，或从 SD 卡复制出的 MIJIA_RECORD_VIDEO 目录）"
        if let current = library.folderURL, FileManager.default.fileExists(atPath: current.path) {
            panel.directoryURL = current
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        setFolder(url)
    }

    func setFolder(_ url: URL) {
        let path = url.path
        mutateLibrary { library in
            if library.folderPath != path {
                library.folderPath = path
            }
        }
        probeCache = [:]
        pendingSleepStart = nil
        selectedEpisodeID = nil
        failedAnalysisPaths = []
        selectedDayStart = SleepCalendar.window(containing: Date()).start
        configurePlaybackForSelectedDay()
        rebuildTimelineData()
        Task { await rescan(showSpinner: true) }
    }

    func rescan(showSpinner: Bool = true) async {
        guard !isScanning else { return }
        guard let folder = library.folderURL else {
            if showSpinner { showNotice("请先选择录像文件夹", style: .info) }
            return
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            if showSpinner {
                showNotice("找不到录像文件夹：\(folder.path)。请点击左侧「更换…」重新选择。", style: .error)
            }
            return
        }

        isScanning = true
        defer { isScanning = false }

        let snapshot = library
        let cacheSnapshot = probeCache
        let result = await ClipScanner.scan(
            folder: folder,
            library: snapshot,
            previousProbeCache: cacheSnapshot
        )

        lastScanDate = Date()
        probeCache = result.probeCache
        let oldClips = clips
        clips = result.clips
        scanIssues = result.issues
        applyClipChanges(from: oldClips, preservePlayhead: playback.playhead)

        if showSpinner {
            if result.clips.isEmpty {
                if result.issues.isEmpty {
                    showNotice("这个文件夹里还没有 MP4 录像。请确认 NAS 转存目录，或把 SD 卡里的 MIJIA_RECORD_VIDEO 文件夹复制过来。", style: .info)
                } else {
                    showNotice("没有读到可播放的录像，跳过 \(result.issues.count) 个无法读取的文件。", style: .error)
                }
            } else if !result.issues.isEmpty {
                showNotice("已读取 \(result.clips.count) 个录像片段，跳过 \(result.issues.count) 个无法读取的文件。", style: .info)
            } else {
                showNotice("已扫描到 \(result.clips.count) 个录像片段", style: .success)
            }
        } else if result.clips.count > oldClips.count {
            showNotice("发现 \(result.clips.count - oldClips.count) 个新录像片段", style: .info)
        }
    }

    /// 片段列表变化后的统一收尾：失效过期分析、确保选中睡眠日有效、重配回放、加载缓存并排队分析。
    /// 录像没有变化时不会打断正在进行的回放。
    private func applyClipChanges(from oldClips: [ClipInfo], preservePlayhead: Date?) {
        // 文件内容变化后：移除过期分析结果，并允许之前分析失败的片段重试。
        let clipByPath = Dictionary(uniqueKeysWithValues: clips.map { ($0.path, $0) })
        let oldByPath = Dictionary(uniqueKeysWithValues: oldClips.map { ($0.path, $0) })
        let changedPaths = Set(clips.compactMap { clip -> String? in
            guard let old = oldByPath[clip.path] else { return clip.path }
            return (old.fileSize != clip.fileSize || old.modificationDate != clip.modificationDate) ? clip.path : nil
        })
        failedAnalysisPaths.subtract(changedPaths)
        var updatedAnalyses = analyses
        var analysesChanged = false
        for (path, analysis) in analyses {
            guard let clip = clipByPath[path], analysis.isValid(for: clip, sampleInterval: analyzer.sampleInterval) else {
                updatedAnalyses.removeValue(forKey: path)
                analysesChanged = true
                continue
            }
        }
        if analysesChanged {
            analyses = updatedAnalyses
        }

        // 如果当前选中的睡眠日已经不存在（例如文件被删除），回到最新的睡眠日。
        rebuildDayOverviews()
        var dayChanged = false
        if !dayOverviews.contains(where: { $0.window.start == selectedDayStart }), let first = dayOverviews.first {
            selectedDayStart = first.window.start
            selectedEpisodeID = nil
            pendingSleepStart = nil
            dayChanged = true
        }

        if dayChanged || clips != oldClips {
            configurePlaybackForSelectedDay(preservePlayhead: dayChanged ? nil : preservePlayhead)
        }
        loadCachedAnalysesForSelectedDay()
        enqueueAnalysisForSelectedDay()
    }

    private func startRefreshTimer() {
        refreshTimer?.invalidate()
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.rescan(showSpinner: false)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    // MARK: - 播放配置

    private func configurePlaybackForSelectedDay(preservePlayhead: Date? = nil) {
        let window = selectedWindow
        let dayClips = TimelineMath.clips(in: window, from: clips)
        let initial = preservePlayhead.map { window.clamped($0) }
        playback.configure(window: window, clips: dayClips, initialTime: initial)
    }

    func selectDay(_ start: Date) {
        guard start != selectedDayStart else { return }
        pendingSleepStart = nil
        selectedEpisodeID = nil
        selectedDayStart = start
        configurePlaybackForSelectedDay()
        loadCachedAnalysesForSelectedDay()
        enqueueAnalysisForSelectedDay()
    }

    // MARK: - 活动分析

    private func rebuildTimelineData() {
        let window = selectedWindow
        let dayClips = TimelineMath.clips(in: window, from: clips)
        let coverage = TimelineMath.mergedCoverage(clips: dayClips, in: window)
        let timed = ActivityTimeline.timedActivity(for: dayClips, in: window, analyses: analyses)
        let quiet = coverage.isEmpty
            ? []
            : QuietSegmentDetector.detect(activity: timed, minDuration: 15 * 60, coverage: coverage)
        let pending = dayClips.contains { analyses[$0.path] == nil && !failedAnalysisPaths.contains($0.path) }
        let scores = timed.map(\.score).sorted()
        let data = DayTimelineData(
            window: window,
            coverage: coverage,
            timedActivity: timed,
            quietSegments: quiet,
            hasPendingAnalysis: pending,
            displayBaseline: ActivityMath.quantile(sorted: scores, p: 0.10),
            displayTop: ActivityMath.quantile(sorted: scores, p: 0.97),
            axisLabels: DayTimelineData.axisLabels(for: window)
        )
        if data != timelineData {
            timelineData = data
        }
    }

    private func loadCachedAnalysesForSelectedDay() {
        var updated = analyses
        var changed = false
        for clip in selectedDayClips where updated[clip.path] == nil {
            if let cached = analyzer.cachedAnalysis(for: clip) {
                updated[clip.path] = cached
                changed = true
            }
        }
        if changed {
            analyses = updated
        }
    }

    private func enqueueAnalysisForSelectedDay() {
        let newPaths = selectedDayClips
            .map(\.path)
            .filter { path in
                analyses[path] == nil
                    && !failedAnalysisPaths.contains(path)
                    && !analyzingClipIDs.contains(path)
                    && !pendingAnalysisPaths.contains(path)
            }
        guard !newPaths.isEmpty else {
            rebuildTimelineData()
            return
        }
        // 优先分析当前选中睡眠日的片段（保持时间顺序）。
        pendingAnalysisPaths.insert(contentsOf: newPaths, at: 0)
        rebuildTimelineData()
        startAnalysisWorkerIfNeeded()
    }

    private func startAnalysisWorkerIfNeeded() {
        guard !analysisWorkerRunning, !pendingAnalysisPaths.isEmpty else { return }
        analysisWorkerRunning = true
        Task { [weak self] in
            await self?.runAnalysisWorker()
        }
    }

    private func runAnalysisWorker() async {
        while !pendingAnalysisPaths.isEmpty {
            let path = pendingAnalysisPaths.removeFirst()
            guard
                let clip = clips.first(where: { $0.path == path }),
                analyses[path] == nil,
                !failedAnalysisPaths.contains(path)
            else { continue }

            analyzingClipIDs.insert(path)
            analysisProgress[path] = 0
            defer {
                analyzingClipIDs.remove(path)
                analysisProgress[path] = nil
            }
            do {
                let analysis = try await analyzer.analyze(clip: clip) { [weak self] progress in
                    Task { @MainActor [weak self] in
                        self?.analysisProgress[path] = progress
                    }
                }
                if let current = clips.first(where: { $0.path == path }) {
                    if analysis.isValid(for: current, sampleInterval: analyzer.sampleInterval) {
                        analyses[path] = analysis
                    } else {
                        // 分析期间文件被替换：重新排队。
                        pendingAnalysisPaths.append(path)
                    }
                }
            } catch is CancellationError {
                rebuildTimelineData()
                break
            } catch {
                failedAnalysisPaths.insert(path)
            }
            rebuildTimelineData()
        }
        analysisWorkerRunning = false
        if !pendingAnalysisPaths.isEmpty {
            startAnalysisWorkerIfNeeded()
        }
    }

    // MARK: - 辅助标注

    /// 在当前位置标记「小萱入睡」。
    func markAsleepHere() {
        let window = selectedWindow
        let time = window.clamped(playback.playhead)
        guard time < window.end else {
            showNotice("当前位置已在睡眠日末尾，请先把时间轴移到入睡的时刻", style: .error)
            return
        }
        pendingSleepStart = time
        showNotice("已标记入睡 \(SleepFormat.shortClock(time))，播放到小萱醒来时点击「标记醒来」", style: .info)
    }

    /// 在当前位置标记「小萱醒来」，把待定的入睡点与当前位置组成一段睡眠。
    func markAwakeHere() {
        guard let start = pendingSleepStart else {
            showNotice("请先在小萱入睡时点击「标记入睡」（快捷键 I）", style: .error)
            return
        }
        let window = selectedWindow
        let end = window.clamped(playback.playhead)
        if let error = AnnotationRules.validate(
            start: start,
            end: end,
            in: window,
            against: library.episodes
        ) {
            var text = error.message(in: window)
            switch error {
            case .invalidRange:
                text += "。当前入睡点是 \(SleepFormat.shortClock(start))"
            case .overlap:
                text += "。请先调整或删除已有记录。"
            case .outsideWindow:
                break
            }
            showNotice(text, style: .error)
            return
        }
        let episode = SleepEpisode(start: start, end: end)
        mutateLibrary { $0.upsert(episode) }
        pendingSleepStart = nil
        selectedEpisodeID = episode.id
        showNotice(
            "已记录睡眠 \(SleepFormat.dayAwareTime(episode.start, in: selectedWindow)) → \(SleepFormat.dayAwareTime(episode.end, in: selectedWindow))，共 \(SleepFormat.duration(episode.duration))",
            style: .success
        )
    }

    func cancelPending() {
        pendingSleepStart = nil
    }

    /// 在当天未被占用的空档里快速添加一段 30 分钟的睡眠，随后可在右侧调整时间。
    func addManualEpisode() {
        let window = selectedWindow
        guard let placement = AnnotationRules.suggestedPlacement(
            around: playback.playhead,
            in: window,
            occupied: dayEpisodes
        ) else {
            showNotice("当前睡眠日的时间都已被记录占满，请先调整或删除已有记录。", style: .error)
            return
        }
        let episode = SleepEpisode(start: placement.start, end: placement.end)
        mutateLibrary { $0.upsert(episode) }
        pendingSleepStart = nil
        selectedEpisodeID = episode.id
        showNotice("已添加一段 30 分钟的记录，可在右侧调整起止时间", style: .info)
    }

    func selectEpisode(_ id: UUID?, seek: Bool = true) {
        selectedEpisodeID = id
        guard seek, let id, let episode = library.episode(withID: id) else { return }
        playback.seek(to: episode.start, resume: false)
    }

    /// 校验并修改一段已有记录。校验不通过时保持原值并给出提示。
    @discardableResult
    func updateEpisode(id: UUID, newStart: Date? = nil, newEnd: Date? = nil) -> Bool {
        guard let existing = library.episode(withID: id) else { return false }
        let start = newStart ?? existing.start
        let end = newEnd ?? existing.end
        let window = selectedWindow
        if let error = AnnotationRules.validate(
            start: start,
            end: end,
            in: window,
            against: library.episodes,
            excluding: id
        ) {
            showNotice(error.message(in: window), style: .error)
            return false
        }
        var updated = existing
        updated.start = start
        updated.end = end
        mutateLibrary { $0.upsert(updated) }
        return true
    }

    /// 微调选中记录的起点 / 终点（秒）。
    func nudgeSelectedEpisode(startDelta: TimeInterval = 0, endDelta: TimeInterval = 0) {
        guard let id = selectedEpisodeID, let episode = library.episode(withID: id) else { return }
        let window = selectedWindow
        var updated = episode
        if startDelta != 0 {
            updated = AnnotationRules.moving(updated, edge: .start, to: episode.start + startDelta, in: window)
        }
        if endDelta != 0 {
            updated = AnnotationRules.moving(updated, edge: .end, to: episode.end + endDelta, in: window)
        }
        guard updated.start != episode.start || updated.end != episode.end else { return }
        updateEpisode(id: id, newStart: updated.start, newEnd: updated.end)
    }

    func deleteSelectedEpisode() {
        guard let id = selectedEpisodeID, let episode = library.episode(withID: id) else { return }
        mutateLibrary { $0.removeEpisode(withID: id) }
        selectedEpisodeID = nil
        showNotice("已删除 \(rangeText(episode)) 的睡眠记录", style: .info)
    }

    private func rangeText(_ episode: SleepEpisode) -> String {
        "\(SleepFormat.dayAwareTime(episode.start, in: selectedWindow)) → \(SleepFormat.dayAwareTime(episode.end, in: selectedWindow))"
    }

    // MARK: - 校时

    /// 覆写某段录像的开始时间（传入界面上显示的生效时间，内部会扣除整体偏移后保存）。
    func setManualStart(for clip: ClipInfo, to resolvedStart: Date) {
        mutateLibrary { $0.setManualStart(effectiveStart: resolvedStart, forPath: clip.path) }
        applyCalibrationChanges()
    }

    func clearManualStart(for clip: ClipInfo) {
        guard library.manualClipStarts[clip.path] != nil else { return }
        mutateLibrary { $0.manualClipStarts.removeValue(forKey: clip.path) }
        applyCalibrationChanges()
    }

    func setGlobalOffset(_ offset: TimeInterval) {
        let rounded = offset.rounded()
        guard rounded != library.globalClipOffset else { return }
        mutateLibrary { $0.globalClipOffset = rounded }
        applyCalibrationChanges()
    }

    private func applyCalibrationChanges() {
        let oldClips = clips
        clips = ClipScanner.clips(fromProbeCache: probeCache, library: library)
        applyClipChanges(from: oldClips, preservePlayhead: playback.playhead)
    }

    // MARK: - 导出

    func exportCSV() {
        guard !library.episodes.isEmpty else {
            showNotice("还没有可导出的睡眠记录", style: .info)
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "小萱睡眠统计_\(SleepFormat.dateKey(Date())).csv"
        panel.title = "导出睡眠统计 CSV"
        panel.prompt = "导出"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let csv = SleepCSVExporter.makeCSV(episodes: library.episodes)
        do {
            try Data(csv.utf8).write(to: url, options: .atomic)
            showNotice("已导出 \(library.episodes.count) 条睡眠记录到 \(url.lastPathComponent)", style: .success)
        } catch {
            showNotice("导出失败：\(error.localizedDescription)", style: .error)
        }
    }

    // MARK: - 提示与持久化

    func showNotice(_ text: String, style: Notice.Style) {
        let newNotice = Notice(text: text, style: style)
        notice = newNotice
        noticeTask?.cancel()
        let duration: UInt64 = style == .error ? 5_000_000_000 : 3_400_000_000
        noticeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: duration)
            guard !Task.isCancelled else { return }
            if self?.notice?.id == newNotice.id {
                self?.notice = nil
            }
        }
    }

    func dismissNotice() {
        noticeTask?.cancel()
        notice = nil
    }

    private func mutateLibrary(_ body: (inout SleepLibrary) -> Void) {
        var updated = library
        body(&updated)
        guard updated != library else { return }
        library = updated
        rebuildDayOverviews()
        do {
            try store.save(updated)
        } catch {
            showNotice("保存失败：\(error.localizedDescription)", style: .error)
        }
    }
}
