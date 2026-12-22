import AppKit
import SleepCore
import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        let red = Double((hex >> 16) & 0xFF) / 255
        let green = Double((hex >> 8) & 0xFF) / 255
        let blue = Double(hex & 0xFF) / 255
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: opacity)
    }
}

/// 应用配色：夜晚的靛蓝紫为主色，橙色表示「醒来 / 当前入睡点」。
enum SleepTheme {
    static let accent = Color(hex: 0x5B5FEF)
    static let accentDeep = Color(hex: 0x3F3FD4)
    static let accentLight = Color(hex: 0x8C90FF)
    static let playhead = Color(hex: 0xFF6B4A)
    static let quiet = Color(hex: 0x38A8E8)
    static let amber = Color(hex: 0xFFB454)
    static let amberDeep = Color(hex: 0xF28C28)
    static let amberInk = Color(hex: 0x2E1800)
    static let mint = Color(hex: 0x18A974)
    static let danger = Color(hex: 0xE5484D)

    static let accentGradient = LinearGradient(
        colors: [accent, accentDeep],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let sleepGradient = LinearGradient(
        colors: [Color(hex: 0x7D7AFF), Color(hex: 0x5B5FEF), Color(hex: 0x3D34C4)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let wakeGradient = LinearGradient(
        colors: [Color(hex: 0xFFC978), Color(hex: 0xFFA53F)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

/// 按下时轻微缩放的按钮反馈。
struct PressScaleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.72), value: configuration.isPressed)
    }
}

/// 顶栏 / 时间轴上的方形小按钮（图标，可选文字）。
struct SoftButtonLabel: View {
    let systemName: String
    var title: String?

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: systemName)
                .font(.system(size: 11.5, weight: .semibold))
            if let title {
                Text(title)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
            }
        }
        .foregroundStyle(Color.primary.opacity(0.82))
        .padding(.horizontal, title == nil ? 9 : 10)
        .frame(height: 30)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

/// DatePicker 只编辑到分钟：保留原时间的秒数（或用 `secondOverride` 指定），组合成一个新时间。
func mergingDatePickerValue(
    _ picked: Date,
    keepingSecondsFrom existing: Date,
    secondOverride: Int? = nil,
    calendar: Calendar = .current
) -> Date {
    var components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: picked)
    components.second = secondOverride ?? calendar.component(.second, from: existing)
    return calendar.date(from: components) ?? picked
}
