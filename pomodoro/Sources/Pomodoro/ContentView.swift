import AppKit
import PomodoroCore
import SwiftUI

/// 主窗口内容：阶段切换、环形倒计时、控制按钮和今日统计。
struct ContentView: View {
    @ObservedObject var engine: PomodoroEngine
    @Environment(\.openSettings) private var openSettings
    @Namespace private var phaseNamespace

    var body: some View {
        ZStack {
            background

            VStack(spacing: 0) {
                header
                    .padding(.horizontal, 30)
                    .padding(.top, 12)

                phasePicker
                    .padding(.horizontal, 34)
                    .padding(.top, 12)

                TimerRingView(
                    phase: engine.phase,
                    progress: engine.progress,
                    timeText: formattedTime(engine.remaining),
                    statusText: statusText
                )
                .padding(.top, 2)

                cycleDots

                controls
                    .padding(.top, 12)

                statsCard
                    .padding(.horizontal, 30)
                    .padding(.top, 18)

                shortcutHints
                    .padding(.top, 12)
                    .padding(.bottom, 14)
            }
        }
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - 背景

    private var background: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            LinearGradient(
                colors: [
                    engine.phase.accent.opacity(0.22),
                    engine.phase.accent.opacity(0.06),
                    Color.clear
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            GeometryReader { proxy in
                Circle()
                    .fill(engine.phase.light.opacity(0.22))
                    .frame(width: 320, height: 320)
                    .blur(radius: 90)
                    .position(x: proxy.size.width - 20, y: 70)
                Circle()
                    .fill(engine.phase.accent.opacity(0.12))
                    .frame(width: 280, height: 280)
                    .blur(radius: 90)
                    .position(x: 20, y: proxy.size.height - 50)
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.55), value: engine.phase)
    }

    // MARK: - 顶栏

    private var header: some View {
        HStack {
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: "timer")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(engine.phase.accent)
                Text("番茄时钟")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
            }
            Spacer()
        }
        .overlay(alignment: .trailing) {
            Button {
                NSApp.activate(ignoringOtherApps: true)
                openSettings()
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Color.primary.opacity(0.06)))
                    .contentShape(Circle())
            }
            .buttonStyle(PressScaleButtonStyle())
            .help("设置 (⌘,)")
            .accessibilityLabel("设置")
        }
    }

    // MARK: - 阶段切换

    private var phasePicker: some View {
        HStack(spacing: 4) {
            ForEach(Phase.allCases, id: \.self) { item in
                let isSelected = item == engine.phase
                Button {
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
                        engine.selectPhase(item)
                    }
                } label: {
                    Text(item.title)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(isSelected ? Color.white : Color.primary.opacity(0.62))
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(item.gradient)
                                    .matchedGeometryEffect(id: "selectedPhase", in: phaseNamespace)
                                    .shadow(color: item.accent.opacity(0.32), radius: 5, x: 0, y: 2)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("切换到\(item.title)")
                .accessibilityLabel("切换到\(item.title)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Capsule().fill(Color.primary.opacity(0.06)))
        .overlay(Capsule().stroke(Color.primary.opacity(0.05), lineWidth: 1))
    }

    // MARK: - 倒计时状态文案

    private var statusText: String {
        if engine.isRunning { return engine.phase.runningStatus }
        if engine.hasStartedCurrentSession { return "已暂停 · 按空格继续" }
        return engine.phase.idleStatus
    }

    // MARK: - 本轮进度圆点

    private var cycleDots: some View {
        let total = engine.settings.longBreakInterval
        let completed = engine.displayedCompletedInCycle

        return VStack(spacing: 7) {
            HStack(spacing: 10) {
                ForEach(0..<total, id: \.self) { index in
                    if index < completed {
                        ZStack {
                            Circle()
                                .fill(engine.phase.gradient)
                                .frame(width: 15, height: 15)
                            Image(systemName: "checkmark")
                                .font(.system(size: 7.5, weight: .heavy))
                                .foregroundStyle(.white)
                        }
                    } else if index == completed {
                        Circle()
                            .fill(engine.phase.accent.opacity(0.16))
                            .frame(width: 15, height: 15)
                            .overlay(Circle().stroke(engine.phase.accent, lineWidth: 2))
                    } else {
                        Circle()
                            .fill(Color.primary.opacity(0.12))
                            .frame(width: 15, height: 15)
                    }
                }
            }
            .frame(height: 18)

            Text("本轮进度 \(completed) / \(total)")
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.75), value: completed)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("本轮已完成 \(completed) 个，共 \(total) 个番茄")
    }

    // MARK: - 控制按钮

    private var primaryLabel: String {
        if engine.isRunning { return "暂停" }
        if engine.hasStartedCurrentSession { return "继续" }
        return engine.phase.actionTitle
    }

    private var primaryIcon: String {
        engine.isRunning ? "pause.fill" : "play.fill"
    }

    private var canReset: Bool {
        engine.hasStartedCurrentSession || engine.isRunning
    }

    private var controls: some View {
        HStack(spacing: 18) {
            CircularIconButton(
                systemName: "arrow.counterclockwise",
                helpText: "重置 (⌘R)",
                isEnabled: canReset
            ) {
                engine.reset()
            }

            Button {
                engine.toggle()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: primaryIcon)
                        .font(.system(size: 15, weight: .bold))
                    Text(primaryLabel)
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                }
                .foregroundStyle(.white)
                .frame(width: 176, height: 56)
                .background(Capsule().fill(engine.phase.gradient))
                .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
                .shadow(color: engine.phase.accent.opacity(0.35), radius: 12, x: 0, y: 6)
                .contentShape(Capsule())
                .animation(.easeInOut(duration: 0.25), value: engine.phase)
            }
            .buttonStyle(PressScaleButtonStyle())
            .accessibilityLabel(primaryLabel)

            CircularIconButton(
                systemName: "forward.end.fill",
                helpText: "跳过 (⌘→)",
                isEnabled: true
            ) {
                engine.skip()
            }
        }
    }

    // MARK: - 统计卡片

    private var statsCard: some View {
        HStack(spacing: 0) {
            StatItem(
                icon: "checkmark.seal.fill",
                title: "今日番茄",
                value: "\(engine.today.sessions)",
                unit: "个",
                accent: engine.phase.accent
            )
            statDivider
            StatItem(
                icon: "clock.fill",
                title: "专注时长",
                value: "\(engine.today.focusMinutes)",
                unit: "分钟",
                accent: engine.phase.accent
            )
            statDivider
            StatItem(
                icon: "flag.checkered",
                title: "本轮目标",
                value: "\(engine.displayedCompletedInCycle) / \(engine.settings.longBreakInterval)",
                unit: nil,
                accent: engine.phase.accent
            )
        }
        .padding(.vertical, 13)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(.regularMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
        .animation(.easeInOut(duration: 0.3), value: engine.phase)
    }

    private var statDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.08))
            .frame(width: 1, height: 32)
    }

    // MARK: - 快捷键提示

    private var shortcutHints: some View {
        HStack(spacing: 14) {
            HintChip(keys: "空格", label: "开始 / 暂停")
            HintChip(keys: "⌘R", label: "重置")
            HintChip(keys: "⌘→", label: "跳过")
        }
    }
}

// MARK: - 环形倒计时

struct TimerRingView: View {
    let phase: Phase
    let progress: Double
    let timeText: String
    let statusText: String

    var body: some View {
        ZStack {
            TickRing(color: phase.accent)
                .frame(width: 300, height: 300)

            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [phase.accent.opacity(0.11), phase.accent.opacity(0.02)],
                            center: .center,
                            startRadius: 0,
                            endRadius: 96
                        )
                    )
                    .padding(24)

                Circle()
                    .stroke(Color.primary.opacity(0.07), style: StrokeStyle(lineWidth: 14, lineCap: .round))

                Circle()
                    .trim(from: 0, to: CGFloat(progress))
                    .stroke(phase.ringGradient, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: phase.accent.opacity(0.35), radius: 7, x: 0, y: 3)

                GeometryReader { proxy in
                    let radius = min(proxy.size.width, proxy.size.height) / 2 - 7
                    let angle = progress * 2 * .pi - .pi / 2
                    Circle()
                        .fill(Color.white)
                        .frame(width: 12, height: 12)
                        .overlay(Circle().stroke(phase.accent, lineWidth: 3))
                        .shadow(color: phase.accent.opacity(0.45), radius: 4, x: 0, y: 1)
                        .position(
                            x: proxy.size.width / 2 + cos(angle) * radius,
                            y: proxy.size.height / 2 + sin(angle) * radius
                        )
                        .opacity(progress > 0.004 ? 1 : 0)
                }

                centerContent
            }
            .frame(width: 244, height: 244)
            .animation(.linear(duration: 0.25), value: progress)
        }
        .frame(width: 300, height: 300)
        .animation(.easeInOut(duration: 0.35), value: phase)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(phase.title)，剩余 \(timeText)，\(statusText)")
    }

    private var centerContent: some View {
        VStack(spacing: 1) {
            HStack(spacing: 5) {
                Image(systemName: phase.iconName)
                    .font(.system(size: 11, weight: .bold))
                Text(phase.title)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .tracking(1.2)
            }
            .foregroundStyle(phase.accent)
            .padding(.bottom, 2)

            Text(timeText)
                .font(.system(size: 60, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .frame(width: 200)

            Text(statusText)
                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: 190)
        }
    }
}

/// 围绕进度环的 60 个刻度，每 5 格加粗，像钟表外圈。
struct TickRing: View {
    let color: Color

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let outerRadius = min(size.width, size.height) / 2 - 2

            for index in 0..<60 {
                let isMajor = index % 5 == 0
                let angle = Double(index) / 60 * 2 * .pi - .pi / 2
                let length: CGFloat = isMajor ? 9 : 4
                let innerRadius = outerRadius - length

                var path = Path()
                path.move(to: CGPoint(
                    x: center.x + cos(angle) * innerRadius,
                    y: center.y + sin(angle) * innerRadius
                ))
                path.addLine(to: CGPoint(
                    x: center.x + cos(angle) * outerRadius,
                    y: center.y + sin(angle) * outerRadius
                ))
                context.stroke(
                    path,
                    with: .color(color.opacity(isMajor ? 0.30 : 0.14)),
                    style: StrokeStyle(lineWidth: isMajor ? 2 : 1.2, lineCap: .round)
                )
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - 小组件

struct StatItem: View {
    let icon: String
    let title: String
    let value: String
    let unit: String?
    let accent: Color

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(accent)
                Text(title)
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText())
                if let unit {
                    Text(unit)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
            .animation(.snappy, value: value)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

struct HintChip: View {
    let keys: String
    let label: String

    var body: some View {
        HStack(spacing: 5) {
            Text(keys)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color.primary.opacity(0.07))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
                )
            Text(label)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
        }
    }
}
