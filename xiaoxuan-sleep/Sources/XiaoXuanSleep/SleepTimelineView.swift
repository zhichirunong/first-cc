import SleepCore
import SwiftUI

/// 时间轴布局常量（画布坐标原点在左上角）。
struct TimelineMetrics {
    static let canvasHeight: CGFloat = 136
    static let horizontalInset: CGFloat = 10
    static let activityTop: CGFloat = 4
    static let activityHeight: CGFloat = 60
    static let episodesTop: CGFloat = 72
    static let episodesHeight: CGFloat = 34
    static let axisTop: CGFloat = 116

    let size: CGSize

    var plotLeft: CGFloat { Self.horizontalInset }
    var plotWidth: CGFloat { max(1, size.width - 2 * Self.horizontalInset) }

    var activityRect: CGRect {
        CGRect(x: plotLeft, y: Self.activityTop, width: plotWidth, height: Self.activityHeight)
    }

    var episodesRect: CGRect {
        CGRect(x: plotLeft, y: Self.episodesTop, width: plotWidth, height: Self.episodesHeight)
    }

    func x(for date: Date, window: SleepDayWindow) -> CGFloat {
        plotLeft + plotWidth * CGFloat(window.fraction(of: date))
    }

    func date(atX x: CGFloat, window: SleepDayWindow) -> Date {
        window.date(atFraction: Double((x - plotLeft) / plotWidth))
    }

    /// 色块在时间轴上的可视矩形（很短的记录保证至少 6pt 宽，方便看到和点击）。
    func episodeVisualRect(start: Date, end: Date, window: SleepDayWindow) -> CGRect {
        let xa = max(plotLeft, min(plotLeft + plotWidth, x(for: start, window: window)))
        let xb = max(plotLeft, min(plotLeft + plotWidth, x(for: end, window: window)))
        let x0 = min(xa, xb)
        let width = max(6, abs(xb - xa))
        let clampedX = min(x0, plotLeft + plotWidth - width)
        return CGRect(x: clampedX, y: Self.episodesTop + 2, width: width, height: Self.episodesHeight - 4)
    }
}

struct EpisodeDragPreview: Equatable {
    let id: UUID
    let start: Date
    let end: Date
}

/// 24 小时辅助标注时间轴：活动强度、安静候选段、已标注睡眠（可拖动两端微调）、待定入睡点、播放头。
struct SleepTimelineView: View {
    let timeline: DayTimelineData
    let episodes: [SleepEpisode]
    let selectedEpisodeID: UUID?
    let pendingStart: Date?
    let playback: PlaybackController
    let onSeek: (Date) -> Void
    let onSelectEpisode: (UUID) -> Void
    let onChangeEpisode: (UUID, Date, Date) -> Void

    @State private var dragMode: DragMode = .idle
    @State private var dragPreview: EpisodeDragPreview?

    private enum DragMode: Equatable {
        case idle
        case scrub
        case edge(id: UUID, isStart: Bool)
        case clickEpisode
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            legend
            GeometryReader { proxy in
                let metrics = TimelineMetrics(size: proxy.size)
                ZStack(alignment: .topLeading) {
                    TimelineCanvas(
                        timeline: timeline,
                        episodes: episodes,
                        selectedEpisodeID: selectedEpisodeID,
                        pendingStart: pendingStart,
                        dragPreview: dragPreview
                    )
                    .equatable()

                    TimelinePlayhead(timeline: timeline, playback: playback)
                }
                .contentShape(Rectangle())
                .gesture(dragGesture(metrics: metrics, window: timeline.window))
            }
            .frame(height: TimelineMetrics.canvasHeight)
        }
        .padding(.horizontal, 14)
        .padding(.top, 9)
        .padding(.bottom, 8)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.regularMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    // MARK: - 图例

    private var legend: some View {
        HStack(spacing: 11) {
            legendItem(color: SleepTheme.accent, text: "活动强度")
            legendItem(color: SleepTheme.quiet.opacity(0.85), text: "安静候选（仅提示）")
            legendItem(color: SleepTheme.accentDeep, text: "已标记睡眠")
            if pendingStart != nil {
                legendItem(color: SleepTheme.amber, text: "入睡点")
            }
            Spacer(minLength: 6)
            Text("点击跳转 · 拖动已选色块两端微调")
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
    }

    private func legendItem(color: Color, text: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(color)
                .frame(width: 9, height: 9)
            Text(text)
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    // MARK: - 手势

    private func dragGesture(metrics: TimelineMetrics, window: SleepDayWindow) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let location = value.location

                if dragMode == .idle {
                    // 1. 按在已选中记录两端的手柄上 → 拖动边界
                    if let selectedID = selectedEpisodeID,
                       let episode = episodes.first(where: { $0.id == selectedID }) {
                        let rect = metrics.episodeVisualRect(start: episode.start, end: episode.end, window: window)
                        if metrics.episodesRect.insetBy(dx: 0, dy: -8).contains(location) {
                            let startHandle = rect.minX + 3
                            let endHandle = rect.maxX - 3
                            let dStart = abs(location.x - startHandle)
                            let dEnd = abs(location.x - endHandle)
                            if min(dStart, dEnd) <= 9 {
                                dragMode = dStart <= dEnd
                                    ? .edge(id: selectedID, isStart: true)
                                    : .edge(id: selectedID, isStart: false)
                            }
                        }
                    }

                    // 2. 点在其他记录色块上 → 选中该记录
                    if dragMode == .idle,
                       let hit = episodeHit(at: location, metrics: metrics, window: window, excluding: selectedEpisodeID) {
                        onSelectEpisode(hit.id)
                        dragMode = .clickEpisode
                        return
                    }

                    // 3. 其他位置 → 松手时跳转播放位置
                    if dragMode == .idle {
                        dragMode = .scrub
                    }
                }

                switch dragMode {
                case .edge(let id, let isStart):
                    guard let episode = episodes.first(where: { $0.id == id }) else { return }
                    let snapped = snapToTenSeconds(metrics.date(atX: location.x, window: window))
                    let edge: EpisodeEdge = isStart ? .start : .end
                    let updated = AnnotationRules.moving(episode, edge: edge, to: snapped, in: window)
                    dragPreview = EpisodeDragPreview(id: id, start: updated.start, end: updated.end)
                case .scrub, .clickEpisode, .idle:
                    break
                }
            }
            .onEnded { value in
                let mode = dragMode
                let preview = dragPreview
                dragMode = .idle
                dragPreview = nil

                switch mode {
                case .scrub:
                    let raw = metrics.date(atX: value.location.x, window: window)
                    let rounded = Date(timeIntervalSince1970: raw.timeIntervalSince1970.rounded())
                    onSeek(rounded)
                case .edge(let id, _):
                    guard let preview, let episode = episodes.first(where: { $0.id == id }) else { return }
                    if preview.start != episode.start || preview.end != episode.end {
                        onChangeEpisode(id, preview.start, preview.end)
                    }
                case .clickEpisode, .idle:
                    break
                }
            }
    }

    private func episodeHit(
        at location: CGPoint,
        metrics: TimelineMetrics,
        window: SleepDayWindow,
        excluding: UUID?
    ) -> SleepEpisode? {
        let lane = metrics.episodesRect.insetBy(dx: 0, dy: -4)
        guard lane.contains(location) else { return nil }
        for episode in episodes.reversed() where episode.id != excluding {
            let rect = metrics.episodeVisualRect(start: episode.start, end: episode.end, window: window)
                .insetBy(dx: -2, dy: 0)
            if rect.contains(location) {
                return episode
            }
        }
        return nil
    }

    private func snapToTenSeconds(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 10).rounded() * 10)
    }
}

// MARK: - 静态画布（活动、候选段、睡眠色块、待定标记、坐标轴）

struct TimelineCanvas: View, Equatable {
    let timeline: DayTimelineData
    let episodes: [SleepEpisode]
    let selectedEpisodeID: UUID?
    let pendingStart: Date?
    let dragPreview: EpisodeDragPreview?

    var body: some View {
        Canvas { context, size in
            draw(in: &context, size: size)
        }
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let window = timeline.window
        let metrics = TimelineMetrics(size: size)
        let plotLeft = metrics.plotLeft
        let plotWidth = metrics.plotWidth
        let duration = max(window.duration, 1)

        // 活动区与记录区底色
        context.fill(
            Path(roundedRect: metrics.activityRect, cornerRadius: 10),
            with: .color(Color.primary.opacity(0.045))
        )
        context.fill(
            Path(roundedRect: metrics.episodesRect.insetBy(dx: 0, dy: -2), cornerRadius: 8),
            with: .color(Color.primary.opacity(0.03))
        )

        // 小时网格与刻度标签（每 3 小时一格）
        for index in 0...8 {
            let fraction = Double(index) / 8
            let x = plotLeft + plotWidth * CGFloat(fraction)
            if index != 0 && index != 8 {
                var line = Path()
                line.move(to: CGPoint(x: x, y: metrics.activityRect.minY + 5))
                line.addLine(to: CGPoint(x: x, y: metrics.episodesRect.maxY))
                context.stroke(
                    line,
                    with: .color(Color.primary.opacity(0.07)),
                    style: StrokeStyle(lineWidth: 1, dash: [2, 3])
                )
            }
            let label = Text(timeline.axisLabels[index])
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundColor(.secondary)
            let anchor: UnitPoint = index == 0 ? .leading : (index == 8 ? .trailing : .center)
            context.draw(label, at: CGPoint(x: x, y: TimelineMetrics.axisTop + 8), anchor: anchor)
        }

        // 录像覆盖区间
        for interval in timeline.coverage {
            let x0 = metrics.x(for: max(interval.start, window.start), window: window)
            let x1 = metrics.x(for: min(interval.end, window.end), window: window)
            guard x1 > x0 else { continue }
            let rect = CGRect(
                x: x0,
                y: metrics.activityRect.minY + 3,
                width: max(1, x1 - x0),
                height: metrics.activityRect.height - 6
            )
            context.fill(Path(roundedRect: rect, cornerRadius: 5), with: .color(Color.primary.opacity(0.07)))
        }

        // 安静候选段（仅提示）
        for segment in timeline.quietSegments {
            let start = max(segment.start, window.start)
            let end = min(segment.end, window.end)
            guard end > start else { continue }
            let x0 = metrics.x(for: start, window: window)
            let x1 = metrics.x(for: end, window: window)
            let rect = CGRect(
                x: x0,
                y: metrics.activityRect.minY + 4,
                width: max(2, x1 - x0),
                height: metrics.activityRect.height - 8
            )
            let path = Path(roundedRect: rect, cornerRadius: 6)
            context.fill(path, with: .color(SleepTheme.quiet.opacity(0.13)))
            context.stroke(
                path,
                with: .color(SleepTheme.quiet.opacity(0.55)),
                style: StrokeStyle(lineWidth: 1, dash: [4, 3])
            )
        }

        // 活动柱：把 5 秒采样合并到像素列，每列取最大活动值。
        // 不同摄像头、不同分辨率下的原始分数差异很大，所以按当天的分位数做相对显示。
        if !timeline.timedActivity.isEmpty {
            let baseline = timeline.displayBaseline
            let top = timeline.displayTop
            let spread = top - baseline
            let relative = spread >= 0.004

            let bins = max(1, Int(plotWidth.rounded()))
            var maxScores = [Double](repeating: -1, count: bins)
            for sample in timeline.timedActivity {
                let fraction = sample.time.timeIntervalSince(window.start) / duration
                guard fraction >= 0, fraction < 1 else { continue }
                let bin = min(bins - 1, max(0, Int(fraction * Double(bins))))
                if sample.score > maxScores[bin] {
                    maxScores[bin] = sample.score
                }
            }
            let bottom = metrics.activityRect.maxY - 4
            let maxBarHeight = metrics.activityRect.height - 10
            let binWidth = plotWidth / CGFloat(bins)
            for (bin, score) in maxScores.enumerated() where score >= 0 {
                let level: Double
                if relative {
                    level = min(max((score - baseline) / spread, 0), 1)
                } else {
                    level = min(max(score / max(top, 0.02), 0), 1)
                }
                let height = 2.5 + CGFloat(pow(level, 0.7)) * (maxBarHeight - 2.5)
                let rect = CGRect(
                    x: plotLeft + CGFloat(bin) * binWidth,
                    y: bottom - height,
                    width: binWidth + 0.6,
                    height: height
                )
                let alpha = 0.26 + 0.64 * min(1, level * 1.6)
                context.fill(Path(rect), with: .color(SleepTheme.accent.opacity(alpha)))
            }
        }

        if timeline.coverage.isEmpty {
            let text = Text("这一天没有录像")
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundColor(.secondary.opacity(0.75))
            context.draw(
                text,
                at: CGPoint(x: plotLeft + plotWidth / 2, y: metrics.activityRect.midY),
                anchor: .center
            )
        }

        // 睡眠记录色块
        var displayedEpisodes = episodes
        if let dragPreview, let index = displayedEpisodes.firstIndex(where: { $0.id == dragPreview.id }) {
            let original = displayedEpisodes[index]
            displayedEpisodes[index] = SleepEpisode(id: original.id, start: dragPreview.start, end: dragPreview.end)
        }

        for episode in displayedEpisodes {
            let rect = metrics.episodeVisualRect(start: episode.start, end: episode.end, window: window)
            let path = Path(roundedRect: rect, cornerRadius: 7)
            let isSelected = episode.id == selectedEpisodeID

            context.fill(
                path,
                with: .linearGradient(
                    Gradient(colors: [SleepTheme.accentLight, SleepTheme.accent, SleepTheme.accentDeep]),
                    startPoint: CGPoint(x: rect.minX, y: rect.minY),
                    endPoint: CGPoint(x: rect.maxX, y: rect.maxY)
                )
            )
            context.stroke(path, with: .color(Color.white.opacity(isSelected ? 0.95 : 0.16)), lineWidth: isSelected ? 2 : 1)

            if isSelected {
                for handleX in [rect.minX + 3, rect.maxX - 3] {
                    let handle = CGRect(x: handleX - 3, y: metrics.episodesRect.midY - 9, width: 6, height: 18)
                    let handlePath = Path(roundedRect: handle, cornerRadius: 3)
                    context.fill(handlePath, with: .color(.white))
                    context.stroke(handlePath, with: .color(SleepTheme.accent), lineWidth: 1.5)
                }
            }

            if rect.width >= 104 {
                let labelText = "\(SleepFormat.shortClock(episode.start)) → \(SleepFormat.shortClock(episode.end))"
                let label = Text(labelText)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundColor(.white)
                context.draw(label, at: CGPoint(x: rect.midX, y: rect.midY), anchor: .center)
            }
        }

        // 待定的入睡点标记
        if let pendingStart, pendingStart >= window.start, pendingStart <= window.end {
            let x = metrics.x(for: pendingStart, window: window)
            var line = Path()
            line.move(to: CGPoint(x: x, y: metrics.episodesRect.minY - 4))
            line.addLine(to: CGPoint(x: x, y: metrics.episodesRect.maxY + 2))
            context.stroke(line, with: .color(SleepTheme.amberDeep), style: StrokeStyle(lineWidth: 2, lineCap: .round))

            let resolved = context.resolve(
                Text("入睡 \(SleepFormat.shortClock(pendingStart))")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundColor(SleepTheme.amberInk)
            )
            let measured = resolved.measure(in: CGSize(width: 160, height: 24))
            let flagWidth = measured.width + 12
            let flagX = min(max(x - flagWidth / 2, plotLeft), plotLeft + plotWidth - flagWidth)
            let flagRect = CGRect(x: flagX, y: metrics.episodesRect.minY - 22, width: flagWidth, height: 17)
            context.fill(Path(roundedRect: flagRect, cornerRadius: 5), with: .color(SleepTheme.amber))
            context.draw(resolved, at: CGPoint(x: flagRect.midX, y: flagRect.midY), anchor: .center)
        }

        if displayedEpisodes.isEmpty && pendingStart == nil {
            let text = Text("还没有睡眠记录")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundColor(.secondary.opacity(0.7))
            context.draw(
                text,
                at: CGPoint(x: plotLeft + plotWidth / 2, y: metrics.episodesRect.midY),
                anchor: .center
            )
        }
    }
}

// MARK: - 播放头

/// 只观察回放控制器的播放头，这样 0.15 秒一次的时间更新不会让整个中栏重算。
struct TimelinePlayhead: View {
    let timeline: DayTimelineData
    @ObservedObject var playback: PlaybackController

    var body: some View {
        GeometryReader { proxy in
            let metrics = TimelineMetrics(size: proxy.size)
            let x = metrics.x(for: playback.playhead, window: timeline.window)
            ZStack(alignment: .topLeading) {
                Rectangle()
                    .fill(SleepTheme.playhead)
                    .frame(width: 2, height: metrics.episodesRect.maxY - metrics.activityRect.minY + 6)
                    .offset(x: x - 1, y: metrics.activityRect.minY - 2)
                    .shadow(color: SleepTheme.playhead.opacity(0.45), radius: 4)
                Circle()
                    .fill(SleepTheme.playhead)
                    .frame(width: 11, height: 11)
                    .overlay(Circle().stroke(Color.white, lineWidth: 2))
                    .shadow(color: Color.black.opacity(0.25), radius: 3, x: 0, y: 1)
                    .position(x: x, y: metrics.activityRect.minY)
            }
        }
        .allowsHitTesting(false)
    }
}

