import SwiftUI
import PomodoroCore

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        let red = Double((hex >> 16) & 0xFF) / 255
        let green = Double((hex >> 8) & 0xFF) / 255
        let blue = Double(hex & 0xFF) / 255
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: opacity)
    }
}

/// 每个阶段在界面上的文案与配色。
extension Phase {
    var title: String {
        switch self {
        case .focus: return "专注"
        case .shortBreak: return "短休息"
        case .longBreak: return "长休息"
        }
    }

    var iconName: String {
        switch self {
        case .focus: return "bolt.fill"
        case .shortBreak: return "cup.and.saucer.fill"
        case .longBreak: return "leaf.fill"
        }
    }

    var menuBarIconName: String {
        switch self {
        case .focus: return "timer"
        case .shortBreak: return "cup.and.saucer.fill"
        case .longBreak: return "leaf.fill"
        }
    }

    /// 主色，用于按钮、描边等。都保证白色文字有足够的对比度。
    var accent: Color {
        switch self {
        case .focus: return Color(hex: 0xE8513F)
        case .shortBreak: return Color(hex: 0x109C84)
        case .longBreak: return Color(hex: 0x3B7BE0)
        }
    }

    var light: Color {
        switch self {
        case .focus: return Color(hex: 0xFF9070)
        case .shortBreak: return Color(hex: 0x4FD6BC)
        case .longBreak: return Color(hex: 0x74B0FF)
        }
    }

    var deep: Color {
        switch self {
        case .focus: return Color(hex: 0xC8372C)
        case .shortBreak: return Color(hex: 0x0B7C69)
        case .longBreak: return Color(hex: 0x2A5FC0)
        }
    }

    /// 白色文字时可用的渐变。
    var gradient: LinearGradient {
        LinearGradient(colors: [accent, deep], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// 进度环使用的渐变。
    var ringGradient: LinearGradient {
        LinearGradient(colors: [light, accent, deep], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    var actionTitle: String {
        self == .focus ? "开始专注" : "开始休息"
    }

    var idleStatus: String {
        switch self {
        case .focus: return "准备好了就开始吧"
        case .shortBreak: return "起来活动一下，放松眼睛"
        case .longBreak: return "好好休息，为下一轮充电"
        }
    }

    var runningStatus: String {
        switch self {
        case .focus: return "保持专注，一次只做一件事"
        case .shortBreak: return "放松一下，离开屏幕"
        case .longBreak: return "深度休息，恢复精力"
        }
    }
}

/// 倒计时文案：向上取整，使 25:00 完整显示第一秒，并在归零时正好变成 00:00。
func formattedTime(_ interval: TimeInterval) -> String {
    let totalSeconds = max(0, Int(ceil(interval)))
    return String(format: "%02d:%02d", totalSeconds / 60, totalSeconds % 60)
}

/// 按下时轻微缩放的按钮反馈。
struct PressScaleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// 主界面上的次级圆形按钮（重置、跳过）。
struct CircularIconButton: View {
    let systemName: String
    let helpText: String
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.primary.opacity(isEnabled ? 0.78 : 0.28))
                .frame(width: 48, height: 48)
                .background(Circle().fill(.regularMaterial))
                .overlay(Circle().stroke(Color.primary.opacity(0.08), lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(PressScaleButtonStyle())
        .disabled(!isEnabled)
        .help(helpText)
        .accessibilityLabel(helpText)
    }
}
