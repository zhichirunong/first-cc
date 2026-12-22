import AppKit
import SleepCore
import SwiftUI

/// 「录像校时」面板：查看每个片段识别出的开始时间，必要时手动修正或整体平移。
struct ClipCalibrationView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let window = model.selectedWindow
        let clips = model.selectedDayClips

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("录像校时")
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                    Text("\(SleepFormat.dayTitle(window)) · 睡眠日 \(SleepFormat.windowRange(window, calendar: .current))")
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("完成") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .tint(SleepTheme.accent)
                    .keyboardShortcut(.defaultAction)
            }

            globalOffsetCard

            if clips.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "film.stack")
                        .font(.system(size: 24, weight: .medium))
                        .foregroundStyle(.tertiary)
                    Text("当前睡眠日没有录像片段")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                    Text("请选择有录像的睡眠日，或先刷新 / 更换录像文件夹。")
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.primary.opacity(0.04))
                )
            } else {
                HStack {
                    Text("本睡眠日的录像片段（\(clips.count) 个）")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("所有片段共 \(SleepFormat.duration(TimelineMath.recordedDuration(clips: clips, in: window)))")
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.tertiary)
                }

                if clips.count <= 4 {
                    clipRows(clips)
                        .frame(maxHeight: .infinity, alignment: .top)
                } else {
                    ScrollView {
                        clipRows(clips)
                    }
                    .frame(maxHeight: .infinity)
                }
            }

            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "info.circle")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.top, 1)
                Text("开始时间的识别顺序：文件名里的日期时间（如 20250222_081500_082432.mp4）→ 视频元数据 → 文件修改时间减去时长。标为「文件时间（估计）」的片段请重点核对。")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(20)
        .frame(width: 640, height: 560)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func clipRows(_ clips: [ClipInfo]) -> some View {
        VStack(spacing: 8) {
            ForEach(clips) { clip in
                ClipCalibrationRow(model: model, clip: clip)
            }
        }
        .padding(.vertical, 2)
        .padding(.horizontal, 2)
    }

    private var globalOffsetCard: some View {
        let offset = model.library.globalClipOffset
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("整体偏移")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                Text("所有片段一起平移，修正摄像头时钟偏差")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            offsetButton("−10分") { model.setGlobalOffset(offset - 600) }
            offsetButton("−1分") { model.setGlobalOffset(offset - 60) }
            Text(offsetText(offset))
                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .frame(minWidth: 66)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                )
            offsetButton("+1分") { model.setGlobalOffset(offset + 60) }
            offsetButton("+10分") { model.setGlobalOffset(offset + 600) }
            offsetButton("归零", enabled: offset != 0) { model.setGlobalOffset(0) }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.primary.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    private func offsetButton(_ title: String, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.primary.opacity(enabled ? 0.75 : 0.28))
                .padding(.horizontal, 7)
                .frame(height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(0.07))
                )
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(PressScaleButtonStyle())
        .disabled(!enabled)
    }

    private func offsetText(_ offset: TimeInterval) -> String {
        let minutes = Int((offset / 60).rounded())
        if minutes == 0 { return "0 分钟" }
        return String(format: "%+d 分钟", minutes)
    }
}

// MARK: - 单个片段校时行

struct ClipCalibrationRow: View {
    @ObservedObject var model: AppModel
    let clip: ClipInfo

    var body: some View {
        let current = model.clips.first(where: { $0.path == clip.path }) ?? clip

        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(current.fileName)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(current.path)
                HStack(spacing: 5) {
                    Text(SleepFormat.clipDuration(current.duration))
                        .foregroundStyle(.secondary)
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Image(systemName: sourceIcon(current.startSource))
                        .font(.system(size: 9.5, weight: .bold))
                    Text(current.startSource.displayName)
                        .fontWeight(.semibold)
                    if current.startSource == .fileSystem {
                        Text("· 请核对")
                            .foregroundStyle(SleepTheme.danger)
                    }
                }
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(sourceColor(current.startSource))
                .lineLimit(1)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 4) {
                HStack(spacing: 6) {
                    DatePicker(
                        "",
                        selection: startBinding(for: current),
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .labelsHidden()
                    .datePickerStyle(.field)

                    Stepper(value: secondsBinding(for: current), in: 0...59) {
                        Text("\(Calendar.current.component(.second, from: current.start))秒")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .frame(width: 32, alignment: .trailing)
                    }
                    .controlSize(.small)
                }

                HStack(spacing: 8) {
                    Text("开始 \(SleepFormat.fullDateTime(current.start))")
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    if model.library.manualClipStarts[current.path] != nil {
                        Button("恢复自动识别") {
                            model.clearManualStart(for: current)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(SleepTheme.accent)
                        .help("移除手动校时，回到按文件名 / 元数据 / 文件时间自动识别的结果（仍会叠加整体偏移）")
                    }
                }
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    private func startBinding(for current: ClipInfo) -> Binding<Date> {
        Binding(
            get: {
                model.clips.first(where: { $0.path == clip.path })?.start ?? current.start
            },
            set: { picked in
                let latest = model.clips.first(where: { $0.path == clip.path }) ?? current
                let combined = mergingDatePickerValue(picked, keepingSecondsFrom: latest.start)
                if combined != latest.start {
                    model.setManualStart(for: latest, to: combined)
                }
            }
        )
    }

    private func secondsBinding(for current: ClipInfo) -> Binding<Int> {
        Binding(
            get: {
                let date = model.clips.first(where: { $0.path == clip.path })?.start ?? current.start
                return Calendar.current.component(.second, from: date)
            },
            set: { newSecond in
                let latest = model.clips.first(where: { $0.path == clip.path }) ?? current
                let clamped = min(max(newSecond, 0), 59)
                let combined = mergingDatePickerValue(latest.start, keepingSecondsFrom: latest.start, secondOverride: clamped)
                guard combined != latest.start else { return }
                model.setManualStart(for: latest, to: combined)
            }
        )
    }

    private func sourceIcon(_ source: ClipStartSource) -> String {
        switch source {
        case .filename: return "doc.text.fill"
        case .metadata: return "film.fill"
        case .manual: return "hand.tap.fill"
        case .fileSystem: return "exclamationmark.triangle.fill"
        }
    }

    private func sourceColor(_ source: ClipStartSource) -> Color {
        switch source {
        case .filename, .metadata: return SleepTheme.mint
        case .manual: return SleepTheme.accent
        case .fileSystem: return SleepTheme.amberDeep
        }
    }
}
