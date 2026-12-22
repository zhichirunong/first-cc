import SleepCore
import SwiftUI

/// 还没选择录像文件夹时的引导页。
struct WelcomeView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 18) {
            appBadge
                .padding(.top, 4)

            VStack(spacing: 8) {
                Text("小萱睡眠记录")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                Text("用米家监控录像，辅助记录小萱每天什么时候入睡、什么时候醒来，并自动统计睡眠时长。")
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .frame(maxWidth: 640)
            }

            HStack(alignment: .top, spacing: 12) {
                stepCard(
                    number: 1,
                    icon: "folder.badge.plus",
                    title: "选择录像文件夹",
                    text: "把米家「NAS 网络存储」自动转存的目录，或从 SD 卡复制出的 MIJIA_RECORD_VIDEO 文件夹交给程序。它会自动发现 MP4，并按文件名 / 元数据识别每段录像的开始时间。"
                )
                stepCard(
                    number: 2,
                    icon: "play.rectangle.fill",
                    title: "回放 + 辅助标注",
                    text: "时间轴显示活动强度与长安静候选段（仅作导航提示，不会自动判定睡眠）。支持 2×–16× 倍速回放，小萱入睡时点「标记入睡」，醒来时点「标记醒来」。"
                )
                stepCard(
                    number: 3,
                    icon: "chart.bar.xaxis",
                    title: "统计与导出",
                    text: "按睡眠日统计入睡、醒来时间和总时长；右侧可精确微调起止时间或拖动时间轴色块，还能一键导出 CSV 表格。"
                )
            }
            .frame(maxWidth: 880)

            VStack(spacing: 9) {
                Button {
                    model.chooseFolder()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "folder.fill")
                            .font(.system(size: 14, weight: .semibold))
                        Text("选择录像文件夹")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 26)
                    .frame(height: 46)
                    .background(Capsule().fill(SleepTheme.sleepGradient))
                    .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
                    .shadow(color: SleepTheme.accent.opacity(0.35), radius: 12, x: 0, y: 6)
                    .contentShape(Capsule())
                }
                .buttonStyle(PressScaleButtonStyle())

                HStack(spacing: 6) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9.5, weight: .semibold))
                    Text("所有录像分析和睡眠记录只在本机处理，不会上传；不需要在本程序里登录米家账号")
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                }
                .foregroundStyle(.secondary)
            }

            HStack(alignment: .top, spacing: 7) {
                Image(systemName: "info.circle.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(SleepTheme.accent)
                    .padding(.top, 1)
                Text("睡眠日按中午 12:00 划分：前一天的午睡和当晚整夜睡眠算同一天，跨午夜的睡眠不会被拆开；没有录像的片段也可以手动添加记录。")
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: 620, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(0.045))
            )
        }
        .padding(.horizontal, 30)
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var appBadge: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(SleepTheme.sleepGradient)
            Image(systemName: "moon.stars.fill")
                .font(.system(size: 38, weight: .bold))
                .foregroundStyle(.white)
        }
        .frame(width: 92, height: 92)
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .stroke(Color.white.opacity(0.22), lineWidth: 1)
        )
        .shadow(color: SleepTheme.accent.opacity(0.38), radius: 20, x: 0, y: 10)
    }

    private func stepCard(number: Int, icon: String, title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(SleepTheme.accent.opacity(0.13))
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(SleepTheme.accent)
                }
                .frame(width: 32, height: 32)

                Text(title)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                Spacer(minLength: 0)
                Text("\(number)")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(.tertiary)
            }
            Text(text)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 148, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.regularMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }
}
