import AppKit
import SleepCore
import SwiftUI

struct ContentView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ZStack {
            background

            if model.hasFolder {
                mainLayout
            } else {
                WelcomeView(model: model)
            }
        }
        .frame(minWidth: 1160, idealWidth: 1220, minHeight: 700, idealHeight: 760)
        .onAppear {
            model.start()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            guard model.hasStarted, model.library.folderURL != nil else { return }
            Task { await model.rescan(showSpinner: false) }
        }
        .sheet(isPresented: $model.showCalibrationSheet) {
            ClipCalibrationView(model: model)
        }
    }

    private var background: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            LinearGradient(
                colors: [
                    SleepTheme.accent.opacity(0.15),
                    Color(hex: 0x8B5CF6).opacity(0.05),
                    Color.clear
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            GeometryReader { proxy in
                Circle()
                    .fill(SleepTheme.accentLight.opacity(0.15))
                    .frame(width: 420, height: 420)
                    .blur(radius: 120)
                    .position(x: proxy.size.width * 0.62, y: 40)
                Circle()
                    .fill(Color(hex: 0xFFB454).opacity(0.07))
                    .frame(width: 340, height: 340)
                    .blur(radius: 110)
                    .position(x: 40, y: proxy.size.height - 30)
            }
        }
        .ignoresSafeArea()
    }

    private var mainLayout: some View {
        HStack(spacing: 0) {
            SidebarView(model: model)
            Divider().opacity(0.5)
            CenterPane(model: model)
            Divider().opacity(0.5)
            EpisodePanel(model: model)
        }
    }
}

/// 中间主区域：睡眠日标题、视频、播放控制、辅助标注按钮和 24 小时时间轴。
struct CenterPane: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 10)

            VideoPane(playback: model.playback, window: model.selectedWindow)
                .padding(.horizontal, 18)
                .frame(maxHeight: .infinity)

            TransportBar(model: model, playback: model.playback)
                .padding(.horizontal, 18)
                .padding(.top, 10)

            AnnotationBar(model: model)
                .padding(.horizontal, 18)
                .padding(.top, 8)

            SleepTimelineView(
                timeline: model.timelineData,
                episodes: model.dayEpisodes,
                selectedEpisodeID: model.selectedEpisodeID,
                pendingStart: model.pendingSleepStart,
                playback: model.playback,
                onSeek: { date in
                    model.playback.seek(to: date)
                },
                onSelectEpisode: { id in
                    model.selectEpisode(id)
                },
                onChangeEpisode: { id, start, end in
                    _ = model.updateEpisode(id: id, newStart: start, newEnd: end)
                }
            )
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) {
            if let notice = model.notice {
                NoticeBanner(notice: notice) {
                    model.dismissNotice()
                }
                .padding(.top, 62)
                .padding(.horizontal, 24)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.86), value: model.notice)
    }

    // MARK: - 顶部标题栏

    private var header: some View {
        let window = model.selectedWindow
        let summary = model.summary(for: window)
        let clipCount = model.selectedDayClips.count

        return HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(SleepFormat.dayTitle(window))
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                    if window.isCurrent() {
                        Text("当前睡眠日")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .foregroundStyle(SleepTheme.accent)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(Capsule().fill(SleepTheme.accent.opacity(0.12)))
                    }
                }
                Text(subtitle(window: window, summary: summary, clipCount: clipCount))
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .layoutPriority(0)

            Spacer(minLength: 6)

            analysisStatus
                .layoutPriority(1)

            Button {
                model.showCalibrationSheet = true
            } label: {
                SoftButtonLabel(systemName: "clock.arrow.2.circlepath", title: "校时")
            }
            .buttonStyle(PressScaleButtonStyle())
            .help("查看和修正录像片段的开始时间")

            Button {
                Task { await model.rescan(showSpinner: true) }
            } label: {
                SoftButtonLabel(systemName: "arrow.clockwise")
            }
            .buttonStyle(PressScaleButtonStyle())
            .disabled(model.isScanning)
            .help("重新扫描录像文件夹")
            .accessibilityLabel("重新扫描")
        }
        .frame(height: 44)
    }

    private func subtitle(window: SleepDayWindow, summary: DaySummary, clipCount: Int) -> String {
        var parts: [String] = [
            "睡眠日 \(SleepFormat.shortClock(window.start)) → 次日 \(SleepFormat.shortClock(window.end))"
        ]
        if clipCount == 0 {
            parts.append("暂无录像")
        } else {
            parts.append("录像覆盖 \(SleepFormat.duration(summary.recordedDuration))")
            parts.append("\(clipCount) 个片段")
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var analysisStatus: some View {
        if model.timelineData.hasPendingAnalysis || model.isAnalyzingSelectedDay {
            let total = max(model.selectedAnalysisTotal, 1)
            let overall = min(1, (Double(model.selectedAnalysisDone) + model.selectedAnalysisCurrentProgress) / Double(total))
            HStack(spacing: 6) {
                ProgressView(value: overall)
                    .progressViewStyle(.linear)
                    .frame(width: 48)
                    .tint(SleepTheme.accent)
                Text(model.isAnalyzingSelectedDay ? "分析活动 \(model.selectedAnalysisDone)/\(model.selectedAnalysisTotal)" : "等待分析活动…")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .padding(.horizontal, 9)
            .frame(height: 28)
            .background(Capsule().fill(Color.primary.opacity(0.055)))
            .help("正在分析录像中的画面活动，只用于绘制活动强度和安静候选段，不会自动判定睡眠")
        } else if !model.selectedDayClips.isEmpty {
            let failedCount = model.selectedDayClips.filter { model.failedAnalysisPaths.contains($0.path) }.count
            if failedCount > 0 {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10, weight: .bold))
                    Text("\(failedCount) 个片段分析失败")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                }
                .foregroundStyle(SleepTheme.amberDeep)
                .padding(.horizontal, 9)
                .frame(height: 28)
                .background(Capsule().fill(SleepTheme.amber.opacity(0.16)))
                .help("这些片段仍可正常播放和标注，只是不显示活动强度曲线")
            } else {
                HStack(spacing: 4) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 10, weight: .bold))
                    Text("活动分析完成")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                }
                .foregroundStyle(SleepTheme.mint)
                .padding(.horizontal, 9)
                .frame(height: 28)
                .background(Capsule().fill(SleepTheme.mint.opacity(0.12)))
                .help("活动曲线和安静候选段已生成，仅用于辅助回看，不会自动判定睡眠")
            }
        }
    }
}
