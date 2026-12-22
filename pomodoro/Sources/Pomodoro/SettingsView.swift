import AppKit
import PomodoroCore
import SwiftUI

/// 「设置」窗口：时长、循环方式、提醒以及统计数据管理。
struct SettingsView: View {
    @ObservedObject var engine: PomodoroEngine
    let notifier: NotificationService
    @State private var showResetConfirmation = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            section("时长") {
                settingRow(
                    icon: "bolt.fill",
                    tint: Phase.focus.accent,
                    title: "专注时长",
                    subtitle: "每个番茄的专注时间"
                ) {
                    IntStepper(value: binding(\.focusMinutes), range: PomodoroSettings.focusMinutesRange)
                }
                rowDivider
                settingRow(
                    icon: "cup.and.saucer.fill",
                    tint: Phase.shortBreak.accent,
                    title: "短休息",
                    subtitle: "每个番茄后的短暂休息"
                ) {
                    IntStepper(value: binding(\.shortBreakMinutes), range: PomodoroSettings.shortBreakMinutesRange)
                }
                rowDivider
                settingRow(
                    icon: "leaf.fill",
                    tint: Phase.longBreak.accent,
                    title: "长休息",
                    subtitle: "完成一轮番茄后的休息"
                ) {
                    IntStepper(value: binding(\.longBreakMinutes), range: PomodoroSettings.longBreakMinutesRange)
                }
            }

            section("循环") {
                settingRow(
                    icon: "repeat",
                    tint: Phase.focus.accent,
                    title: "长休息间隔",
                    subtitle: "每完成几个番茄进行一次长休息"
                ) {
                    IntStepper(
                        value: binding(\.longBreakInterval),
                        range: PomodoroSettings.longBreakIntervalRange,
                        suffix: "个"
                    )
                }
                rowDivider
                toggleRow(
                    icon: "cup.and.saucer.fill",
                    tint: Phase.shortBreak.accent,
                    title: "自动开始休息",
                    subtitle: "专注结束后立即开始休息",
                    isOn: binding(\.autoStartBreaks)
                )
                rowDivider
                toggleRow(
                    icon: "bolt.fill",
                    tint: Phase.focus.accent,
                    title: "自动开始专注",
                    subtitle: "休息结束后立即开始下一个番茄",
                    isOn: binding(\.autoStartFocus)
                )
            }

            section("提醒") {
                toggleRow(
                    icon: "speaker.wave.2.fill",
                    tint: Phase.shortBreak.accent,
                    title: "结束提示音",
                    subtitle: "每个阶段结束时播放提示音",
                    isOn: binding(\.soundEnabled)
                )
                rowDivider
                toggleRow(
                    icon: "bell.fill",
                    tint: Phase.longBreak.accent,
                    title: "系统通知",
                    subtitle: "阶段结束时发送桌面通知",
                    isOn: notificationsBinding
                )
            }

            section("数据") {
                Button {
                    showResetConfirmation = true
                } label: {
                    HStack(spacing: 12) {
                        iconBadge("trash.fill", tint: .red)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("清除全部统计数据")
                                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(.red)
                            Text("已记录 \(totalSessions) 个番茄，清除后无法恢复")
                                .font(.system(size: 11.5, design: .rounded))
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 10)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(totalSessions == 0)
                .opacity(totalSessions == 0 ? 0.45 : 1)
                .help(totalSessions == 0 ? "暂无可清除的统计数据" : "清除所有历史番茄记录")
            }

            HStack {
                Text("所有更改都会自动保存")
                Spacer()
                Text("番茄时钟 1.0")
            }
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 4)
            .padding(.top, 2)
        }
        .padding(22)
        .frame(width: 468)
        .background(Color(nsColor: .windowBackgroundColor))
        .alert("确定要清除全部统计数据吗？", isPresented: $showResetConfirmation) {
            Button("取消", role: .cancel) {}
            Button("清除全部数据", role: .destructive) {
                engine.resetStats()
            }
        } message: {
            Text("所有历史番茄记录将被永久删除。计时设置不会受影响。")
        }
    }

    private var totalSessions: Int {
        engine.history.values.reduce(0) { $0 + $1.sessions }
    }

    // MARK: - 绑定

    private func binding<Value>(_ keyPath: WritableKeyPath<PomodoroSettings, Value>) -> Binding<Value> {
        Binding(
            get: { engine.settings[keyPath: keyPath] },
            set: { newValue in
                var updated = engine.settings
                updated[keyPath: keyPath] = newValue
                engine.updateSettings(updated)
            }
        )
    }

    private var notificationsBinding: Binding<Bool> {
        Binding(
            get: { engine.settings.notificationsEnabled },
            set: { newValue in
                var updated = engine.settings
                updated.notificationsEnabled = newValue
                engine.updateSettings(updated)
                if newValue {
                    notifier.requestAuthorizationIfNeeded()
                }
            }
        )
    }

    // MARK: - 布局组件

    private func section<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)

            VStack(spacing: 0) {
                content()
            }
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.primary.opacity(0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.primary.opacity(0.06), lineWidth: 1)
            )
        }
    }

    private func settingRow<Control: View>(
        icon: String,
        tint: Color,
        title: String,
        subtitle: String,
        @ViewBuilder control: () -> Control
    ) -> some View {
        HStack(spacing: 12) {
            iconBadge(icon, tint: tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                Text(subtitle)
                    .font(.system(size: 11.5, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 10)
            control()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    private func toggleRow(
        icon: String,
        tint: Color,
        title: String,
        subtitle: String,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(spacing: 12) {
            iconBadge(icon, tint: tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                Text(subtitle)
                    .font(.system(size: 11.5, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 10)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(tint)
                .accessibilityLabel(title)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    private func iconBadge(_ icon: String, tint: Color) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(tint.opacity(0.15))
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
        }
        .frame(width: 28, height: 28)
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.07))
            .frame(height: 1)
            .padding(.leading, 54)
    }
}

/// 胶囊形的「− 数值 +」步进器，替代系统 Stepper，视觉更统一。
struct IntStepper: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    var suffix: String = "分钟"

    var body: some View {
        HStack(spacing: 0) {
            stepButton(systemName: "minus", enabled: value > range.lowerBound) {
                value -= 1
            }
            Text("\(value) \(suffix)")
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .frame(minWidth: 64)
                .padding(.horizontal, 2)
            stepButton(systemName: "plus", enabled: value < range.upperBound) {
                value += 1
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.primary.opacity(0.06)))
        .overlay(Capsule().stroke(Color.primary.opacity(0.06), lineWidth: 1))
    }

    private func stepButton(systemName: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Color.primary.opacity(enabled ? 0.8 : 0.25))
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.primary.opacity(enabled ? 0.08 : 0.03)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(systemName == "plus" ? "增加" : "减少")
    }
}
