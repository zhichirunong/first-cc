import AppKit
import SleepCore
import SwiftUI

/// 右侧面板：本睡眠日汇总、睡眠记录列表，以及选中记录的精确微调。
struct EpisodePanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            panelHeader
            summaryCard
            if let pending = model.pendingSleepStart {
                pendingCard(pending)
            }
            episodeList
            if let selected = model.selectedEpisode {
                EpisodeEditor(model: model, episode: selected)
                    .id(selected.id)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .padding(16)
        .frame(width: 306)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(.regularMaterial)
    }

    // MARK: - 标题

    private var panelHeader: some View {
        HStack(spacing: 8) {
            Text("睡眠记录")
                .font(.system(size: 15, weight: .bold, design: .rounded))
            Spacer()
            Button {
                model.addManualEpisode()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "plus")
                        .font(.system(size: 9.5, weight: .bold))
                    Text("手动添加")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 9)
                .frame(height: 26)
                .background(Capsule().fill(Color.primary.opacity(0.06)))
                .contentShape(Capsule())
            }
            .buttonStyle(PressScaleButtonStyle())
            .help("在当天未被占用的空档里添加一段 30 分钟的记录，再在下方调整起止时间")
        }
    }

    // MARK: - 汇总卡片

    private var summaryCard: some View {
        let window = model.selectedWindow
        let summary = model.summary(for: window)
        let episodes = summary.episodes

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: "moon.stars.fill")
                    .font(.system(size: 10, weight: .bold))
                Text("本睡眠日合计")
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(.white.opacity(0.85))

            Text(episodes.isEmpty ? "0分钟" : SleepFormat.duration(summary.totalDuration))
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)

            if episodes.isEmpty {
                Text("还没有记录。播放回放，在小萱入睡和醒来时点击标记。")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.78))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(summaryLine(summary, window: window))
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.86))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(SleepTheme.sleepGradient)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.14), lineWidth: 1)
        )
        .shadow(color: SleepTheme.accent.opacity(0.25), radius: 10, x: 0, y: 4)
    }

    private func summaryLine(_ summary: DaySummary, window: SleepDayWindow) -> String {
        let earliest = summary.earliestBedtime ?? window.start
        let latest = summary.latestWakeTime ?? window.end
        return "\(summary.episodes.count) 段 · \(SleepFormat.dayAwareTime(earliest, in: window)) 入睡 → \(SleepFormat.dayAwareTime(latest, in: window)) 醒来"
    }

    // MARK: - 待定入睡点

    private func pendingCard(_ pending: Date) -> some View {
        let window = model.selectedWindow
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "moon.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(SleepTheme.amberDeep)
                Text("正在标记入睡点")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
            }
            Text("入睡 \(SleepFormat.dayAwareTime(pending, in: window, withSeconds: true))。播放到小萱醒来时点击「标记醒来」。")
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Button {
                    model.markAwakeHere()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "sun.max.fill")
                            .font(.system(size: 11, weight: .bold))
                        Text("标记醒来")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(SleepTheme.amberInk)
                    .frame(maxWidth: .infinity)
                    .frame(height: 30)
                    .background(Capsule().fill(SleepTheme.wakeGradient))
                    .contentShape(Capsule())
                }
                .buttonStyle(PressScaleButtonStyle())

                Button("取消") {
                    model.cancelPending()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                )
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(SleepTheme.amber.opacity(0.16))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(SleepTheme.amber.opacity(0.45), lineWidth: 1)
        )
    }

    // MARK: - 记录列表

    @ViewBuilder
    private var episodeList: some View {
        let episodes = model.summary(for: model.selectedWindow).episodes
        if episodes.isEmpty {
            VStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(SleepTheme.accent.opacity(0.1))
                        .frame(width: 44, height: 44)
                    Image(systemName: "moon.zzz.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(SleepTheme.accent)
                }
                Text("还没有睡眠记录")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                Text("播放回放，找到小萱入睡和醒来的瞬间，\n点击「标记入睡」和「标记醒来」。")
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 22)
            .padding(.horizontal, 10)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            )
            .frame(maxHeight: .infinity, alignment: .top)
        } else {
            if episodes.count <= 4 {
                episodeRows(episodes)
                    .frame(maxHeight: .infinity, alignment: .top)
            } else {
                ScrollView {
                    episodeRows(episodes)
                }
                .frame(maxHeight: .infinity)
            }
        }
    }

    private func episodeRows(_ episodes: [SleepEpisode]) -> some View {
        VStack(spacing: 7) {
            ForEach(Array(episodes.enumerated()), id: \.element.id) { index, episode in
                EpisodeRow(
                    index: index + 1,
                    episode: episode,
                    window: model.selectedWindow,
                    isSelected: model.selectedEpisodeID == episode.id
                ) {
                    model.selectEpisode(episode.id)
                }
            }
        }
        .padding(.vertical, 1)
    }
}

// MARK: - 记录行

struct EpisodeRow: View {
    let index: Int
    let episode: SleepEpisode
    let window: SleepDayWindow
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(isSelected ? AnyShapeStyle(SleepTheme.sleepGradient) : AnyShapeStyle(SleepTheme.accent.opacity(0.14)))
                        .frame(width: 24, height: 24)
                    Text("\(index)")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(isSelected ? Color.white : SleepTheme.accent)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("入睡 \(SleepFormat.dayAwareTime(episode.start, in: window)) → 醒来 \(SleepFormat.dayAwareTime(episode.end, in: window))")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                    Text("共 \(SleepFormat.duration(episode.duration))")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                Spacer(minLength: 2)

                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.tertiary)
                    .opacity(isSelected ? 0.9 : 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? SleepTheme.accent.opacity(0.12) : Color.primary.opacity(isHovering ? 0.06 : 0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(isSelected ? SleepTheme.accent.opacity(0.45) : Color.primary.opacity(0.05), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel("第 \(index) 段，入睡 \(SleepFormat.dayAwareTime(episode.start, in: window))，醒来 \(SleepFormat.dayAwareTime(episode.end, in: window))，共 \(SleepFormat.duration(episode.duration))")
    }
}

// MARK: - 选中记录的编辑器

struct EpisodeEditor: View {
    @ObservedObject var model: AppModel
    let episode: SleepEpisode
    @State private var showDeleteAlert = false

    var body: some View {
        let window = model.selectedWindow

        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("微调这一段")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                Spacer()
                Text("共 \(SleepFormat.duration(episode.duration))")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(SleepTheme.accent)
                    .monospacedDigit()
            }

            boundaryEditor(label: "入睡", icon: "moon.fill", date: episode.start, window: window, isStart: true)

            Divider().opacity(0.6)

            boundaryEditor(label: "醒来", icon: "sun.max.fill", date: episode.end, window: window, isStart: false)

            HStack(spacing: 6) {
                Text("或拖动时间轴色块两端微调")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button {
                    showDeleteAlert = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "trash")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("删除")
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(SleepTheme.danger)
                    .padding(.horizontal, 8)
                    .frame(height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(SleepTheme.danger.opacity(0.1))
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("删除这段睡眠记录")
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.primary.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.primary.opacity(0.07), lineWidth: 1)
        )
        .alert("删除这段睡眠记录？", isPresented: $showDeleteAlert) {
            Button("取消", role: .cancel) {}
            Button("删除记录", role: .destructive) {
                model.deleteSelectedEpisode()
            }
        } message: {
            Text("\(SleepFormat.dayAwareTime(episode.start, in: window, withSeconds: true)) → \(SleepFormat.dayAwareTime(episode.end, in: window, withSeconds: true))，共 \(SleepFormat.duration(episode.duration))。删除后无法恢复。")
        }
    }

    @ViewBuilder
    private func boundaryEditor(
        label: String,
        icon: String,
        date: Date,
        window: SleepDayWindow,
        isStart: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(isStart ? SleepTheme.accent : SleepTheme.amberDeep)
                Text(label)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                Spacer()
                Text(SleepFormat.dayAwareTime(date, in: window, withSeconds: true))
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
            }

            DatePicker(
                "",
                selection: dateBinding(isStart: isStart, fallback: date),
                displayedComponents: [.date, .hourAndMinute]
            )
            .labelsHidden()
            .datePickerStyle(.field)
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 4) {
                nudgeButton("-1分", delta: -60, isStart: isStart)
                nudgeButton("-10秒", delta: -10, isStart: isStart)
                nudgeButton("-1秒", delta: -1, isStart: isStart)
                Spacer(minLength: 4)
                nudgeButton("+1秒", delta: 1, isStart: isStart)
                nudgeButton("+10秒", delta: 10, isStart: isStart)
                nudgeButton("+1分", delta: 60, isStart: isStart)
            }
        }
    }

    private func dateBinding(isStart: Bool, fallback: Date) -> Binding<Date> {
        Binding(
            get: {
                let current = model.library.episode(withID: episode.id) ?? episode
                return isStart ? current.start : current.end
            },
            set: { picked in
                let current = model.library.episode(withID: episode.id) ?? episode
                let currentDate = isStart ? current.start : current.end
                let combined = mergingDatePickerValue(picked, keepingSecondsFrom: currentDate)
                if isStart {
                    model.updateEpisode(id: episode.id, newStart: combined)
                } else {
                    model.updateEpisode(id: episode.id, newEnd: combined)
                }
            }
        )
    }

    private func nudgeButton(_ title: String, delta: TimeInterval, isStart: Bool) -> some View {
        Button {
            model.nudgeSelectedEpisode(startDelta: isStart ? delta : 0, endDelta: isStart ? 0 : delta)
        } label: {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color.primary.opacity(0.75))
                .fixedSize(horizontal: true, vertical: false)
                .frame(height: 24)
                .padding(.horizontal, 5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.primary.opacity(0.07))
                )
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(PressScaleButtonStyle())
        .help(isStart ? "入睡时间 \(title)" : "醒来时间 \(title)")
    }
}
