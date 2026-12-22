import AppKit
import PomodoroCore
import SwiftUI

/// 菜单栏上的实时倒计时标签。
struct MenuBarLabel: View {
    @ObservedObject var engine: PomodoroEngine

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: engine.isRunning ? engine.phase.menuBarIconName : "timer")
            Text(formattedTime(engine.remaining))
                .monospacedDigit()
        }
        .accessibilityLabel("番茄时钟，剩余 \(formattedTime(engine.remaining))")
    }
}

/// 点击菜单栏图标后弹出的快捷面板。
struct MenuBarView: View {
    @ObservedObject var engine: PomodoroEngine
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            summary
            controls
            Divider().opacity(0.6)
            menuActions
        }
        .padding(16)
        .frame(width: 288)
    }

    // MARK: - 顶部概览

    private var summary: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(engine.phase.accent)
                        .frame(width: 7, height: 7)
                    Text(statusTitle)
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                }

                Text(formattedTime(engine.remaining))
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .monospacedDigit()

                Text("今日 \(engine.today.sessions) 个番茄 · 专注 \(engine.today.focusMinutes) 分钟")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            Spacer(minLength: 8)

            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.08), lineWidth: 5)
                Circle()
                    .trim(from: 0, to: CGFloat(engine.progress))
                    .stroke(engine.phase.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: engine.phase.iconName)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(engine.phase.accent)
            }
            .frame(width: 46, height: 46)
            .animation(.linear(duration: 0.25), value: engine.progress)
        }
    }

    private var statusTitle: String {
        if engine.isRunning { return "\(engine.phase.title)中" }
        if engine.hasStartedCurrentSession { return "已暂停 · \(engine.phase.title)" }
        return "\(engine.phase.title) · 未开始"
    }

    private var primaryLabel: String {
        if engine.isRunning { return "暂停" }
        if engine.hasStartedCurrentSession { return "继续" }
        return engine.phase.actionTitle
    }

    private var primaryIcon: String {
        engine.isRunning ? "pause.fill" : "play.fill"
    }

    // MARK: - 操作区

    private var controls: some View {
        HStack(spacing: 8) {
            Button {
                engine.toggle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: primaryIcon)
                        .font(.system(size: 11, weight: .bold))
                    Text(primaryLabel)
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(Capsule().fill(engine.phase.gradient))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(primaryLabel)

            Button {
                engine.reset()
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.primary.opacity(0.75))
                    .frame(width: 34, height: 32)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!engine.hasStartedCurrentSession && !engine.isRunning)
            .opacity(engine.hasStartedCurrentSession || engine.isRunning ? 1 : 0.4)
            .help("重置")
            .accessibilityLabel("重置")

            Button {
                engine.skip()
            } label: {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.primary.opacity(0.75))
                    .frame(width: 34, height: 32)
                    .background(Capsule().fill(Color.primary.opacity(0.07)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("跳过")
            .accessibilityLabel("跳过")
        }
    }

    private var menuActions: some View {
        VStack(spacing: 1) {
            MenuActionRow(icon: "macwindow", title: "打开主窗口") {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "main")
            }
            MenuActionRow(icon: "gearshape", title: "设置…") {
                NSApp.activate(ignoringOtherApps: true)
                openSettings()
            }
            MenuActionRow(icon: "power", title: "退出番茄时钟") {
                NSApp.terminate(nil)
            }
        }
    }
}

/// 菜单面板里的文字按钮行，带悬停高亮。
struct MenuActionRow: View {
    let icon: String
    let title: String
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 18)
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                Spacer()
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(isHovering ? 0.07 : 0))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}
