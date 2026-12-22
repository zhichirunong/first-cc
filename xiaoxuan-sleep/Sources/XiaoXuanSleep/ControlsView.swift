import SleepCore
import SwiftUI

// MARK: - 播放控制条

struct TransportBar: View {
    @ObservedObject var model: AppModel
    @ObservedObject var playback: PlaybackController

    var body: some View {
        let hasClips = !playback.clips.isEmpty
        HStack(spacing: 6) {
            StepButton(title: "−1分", help: "后退 1 分钟 (⇧←)", enabled: hasClips) {
                playback.step(by: -60)
            }
            StepButton(title: "−10秒", help: "后退 10 秒 (←)", enabled: hasClips) {
                playback.step(by: -10)
            }

            PlayPauseButton(playback: playback)

            StepButton(title: "＋10秒", help: "前进 10 秒 (→)", enabled: hasClips) {
                playback.step(by: 10)
            }
            StepButton(title: "＋1分", help: "前进 1 分钟 (⇧→)", enabled: hasClips) {
                playback.step(by: 60)
            }

            Divider()
                .frame(height: 22)
                .padding(.horizontal, 4)

            clockView

            Spacer(minLength: 6)

            Text("倍速")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
            speedPicker
        }
        .frame(height: 40)
    }

    private var clockView: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(SleepFormat.clock(playback.playhead))
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .monospacedDigit()
            Text(dateCaption)
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: true, vertical: true)
        .layoutPriority(1)
    }

    private var dateCaption: String {
        let calendar = Calendar.current
        let c = calendar.dateComponents([.month, .day], from: playback.playhead)
        let prefix = calendar.isDate(playback.playhead, inSameDayAs: playback.window.start) ? "" : "次日 "
        return "\(prefix)\(c.month ?? 0)月\(c.day ?? 0)日"
    }

    private var speedPicker: some View {
        HStack(spacing: 2) {
            ForEach(PlaybackController.availableRates, id: \.self) { candidate in
                let selected = playback.rate == candidate
                Button {
                    playback.setRate(candidate)
                } label: {
                    Text("\(rateText(candidate))×")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(selected ? Color.white : Color.secondary)
                        .frame(width: 34, height: 24)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(SleepTheme.accent)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("\(rateText(candidate)) 倍速播放")
                .accessibilityLabel("\(rateText(candidate)) 倍速")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
    }
}

struct StepButton: View {
    let title: String
    let help: String
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.primary.opacity(enabled ? 0.78 : 0.3))
                .padding(.horizontal, 8)
                .frame(height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                )
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(PressScaleButtonStyle())
        .disabled(!enabled)
        .help(help)
    }
}

struct PlayPauseButton: View {
    @ObservedObject var playback: PlaybackController

    var body: some View {
        Button {
            playback.togglePlay()
        } label: {
            Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(Circle().fill(SleepTheme.accentGradient))
                .overlay(Circle().stroke(Color.white.opacity(0.2), lineWidth: 1))
                .shadow(color: SleepTheme.accent.opacity(0.32), radius: 8, x: 0, y: 4)
                .contentShape(Circle())
        }
        .buttonStyle(PressScaleButtonStyle())
        .disabled(playback.clips.isEmpty)
        .opacity(playback.clips.isEmpty ? 0.45 : 1)
        .help(playback.isPlaying ? "暂停 (空格)" : "播放 (空格)")
        .accessibilityLabel(playback.isPlaying ? "暂停" : "播放")
    }
}

// MARK: - 辅助标注按钮

struct AnnotationBar: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            leftStatus
            Spacer(minLength: 6)
            if model.pendingSleepStart != nil {
                Button("取消") {
                    model.cancelPending()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .frame(height: 32)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                )
                .help("取消待定的入睡点")
            }
            MarkButton(
                title: model.pendingSleepStart == nil ? "标记入睡" : "更新入睡点",
                systemName: "moon.fill",
                key: "I",
                style: .sleep,
                enabled: true
            ) {
                model.markAsleepHere()
            }
            MarkButton(
                title: "标记醒来",
                systemName: "sun.max.fill",
                key: "O",
                style: .wake,
                enabled: model.pendingSleepStart != nil
            ) {
                model.markAwakeHere()
            }
        }
        .frame(height: 36)
    }

    @ViewBuilder
    private var leftStatus: some View {
        if let pending = model.pendingSleepStart {
            HStack(spacing: 6) {
                Image(systemName: "moon.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(SleepTheme.amberDeep)
                Text("入睡点 \(SleepFormat.shortClock(pending))")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text("播到小萱醒来时点右侧「标记醒来」")
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(Capsule().fill(SleepTheme.amber.opacity(0.18)))
            .overlay(Capsule().stroke(SleepTheme.amber.opacity(0.45), lineWidth: 1))
        } else {
            HStack(spacing: 6) {
                Image(systemName: "hand.tap.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(SleepTheme.accent)
                Text("回放时，在小萱入睡的一刻点「标记入睡」，醒来时点「标记醒来」")
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

struct MarkButton: View {
    enum Style {
        case sleep
        case wake
    }

    let title: String
    let systemName: String
    let key: String
    let style: Style
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemName)
                    .font(.system(size: 11.5, weight: .bold))
                Text(title)
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                Text(key)
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1.5)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(keyBackground)
                    )
                    .foregroundStyle(keyForeground)
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(Capsule().fill(background))
            .overlay(Capsule().stroke(overlayStroke, lineWidth: 1))
            .shadow(color: enabled ? shadowColor : .clear, radius: 7, x: 0, y: 3)
            .contentShape(Capsule())
        }
        .buttonStyle(PressScaleButtonStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.42)
        .help("\(title)（快捷键 \(key)）")
    }

    private var foreground: Color {
        style == .sleep ? .white : SleepTheme.amberInk
    }

    private var background: AnyShapeStyle {
        style == .sleep ? AnyShapeStyle(SleepTheme.sleepGradient) : AnyShapeStyle(SleepTheme.wakeGradient)
    }

    private var keyBackground: Color {
        style == .sleep ? Color.white.opacity(0.22) : SleepTheme.amberInk.opacity(0.12)
    }

    private var keyForeground: Color {
        style == .sleep ? .white : SleepTheme.amberInk.opacity(0.85)
    }

    private var overlayStroke: Color {
        style == .sleep ? Color.white.opacity(0.16) : Color.white.opacity(0.38)
    }

    private var shadowColor: Color {
        style == .sleep ? SleepTheme.accent.opacity(0.30) : SleepTheme.amberDeep.opacity(0.30)
    }
}

// MARK: - 顶部消息条

struct NoticeBanner: View {
    let notice: Notice
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: iconName)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(iconColor)
            Text(notice.text)
                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭提示")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.regularMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(iconColor.opacity(0.28), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.12), radius: 12, x: 0, y: 4)
        .frame(maxWidth: 560)
    }

    private var iconName: String {
        switch notice.style {
        case .info: return "info.circle.fill"
        case .success: return "checkmark.circle.fill"
        case .error: return "exclamationmark.triangle.fill"
        }
    }

    private var iconColor: Color {
        switch notice.style {
        case .info: return SleepTheme.accent
        case .success: return SleepTheme.mint
        case .error: return SleepTheme.danger
        }
    }
}
