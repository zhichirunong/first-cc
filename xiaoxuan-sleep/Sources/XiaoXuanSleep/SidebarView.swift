import AppKit
import SleepCore
import SwiftUI

/// 左侧栏：品牌、录像文件夹、睡眠日列表和总体统计。
struct SidebarView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            brandHeader
                .padding(.horizontal, 16)
                .padding(.top, 14)

            folderCard
                .padding(.horizontal, 14)
                .padding(.top, 12)

            HStack {
                Text("睡眠日")
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(String(format: "%02d:00 – 次日 %02d:00", SleepDayConfig.boundaryHour, SleepDayConfig.boundaryHour))
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 6)

            dayList

            Divider().opacity(0.5)

            overviewFooter
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
        }
        .frame(width: 238)
        .frame(maxHeight: .infinity)
        .background(.regularMaterial)
    }

    // MARK: - 睡眠日列表

    @ViewBuilder
    private var dayList: some View {
        let overviews = model.dayOverviews
        if overviews.count <= 8 {
            dayRows(overviews)
                .frame(maxHeight: .infinity, alignment: .top)
        } else {
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(overviews, id: \.window.start) { summary in
                        dayRow(summary)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }
        }
    }

    private func dayRows(_ overviews: [DaySummary]) -> some View {
        VStack(spacing: 4) {
            ForEach(overviews, id: \.window.start) { summary in
                dayRow(summary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
    }

    private func dayRow(_ summary: DaySummary) -> some View {
        DayRow(
            summary: summary,
            isSelected: summary.window.start == model.selectedDayStart
        ) {
            model.selectDay(summary.window.start)
        }
    }

    // MARK: - 顶部品牌

    private var brandHeader: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(SleepTheme.sleepGradient)
                Image(systemName: "moon.stars.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 34, height: 34)
            .shadow(color: SleepTheme.accent.opacity(0.3), radius: 6, x: 0, y: 3)

            VStack(alignment: .leading, spacing: 1) {
                Text("小萱睡眠记录")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                Text("辅助标注 · 本地分析")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: - 录像文件夹卡片

    private var folderCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: model.folderExists ? "folder.fill" : "folder.badge.questionmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(model.folderExists ? SleepTheme.accent : SleepTheme.danger)
                VStack(alignment: .leading, spacing: 1) {
                    Text("录像文件夹")
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                    Text(folderName)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(model.library.folderPath ?? "")
                }
                Spacer(minLength: 4)
                if model.isScanning {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            HStack(spacing: 6) {
                Button {
                    model.chooseFolder()
                } label: {
                    Text("更换…")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary.opacity(0.78))
                        .padding(.horizontal, 9)
                        .frame(height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.primary.opacity(0.07))
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(PressScaleButtonStyle())
                .help("选择 NAS 自动转存目录，或从 SD 卡复制出的 MIJIA_RECORD_VIDEO 文件夹")

                Button {
                    Task { await model.rescan(showSpinner: true) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(Color.primary.opacity(model.isScanning ? 0.3 : 0.75))
                        .frame(width: 24, height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.primary.opacity(0.07))
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(PressScaleButtonStyle())
                .disabled(model.isScanning)
                .help("重新扫描文件夹（程序每 60 秒也会自动检查新文件）")
                .accessibilityLabel("重新扫描")

                Spacer(minLength: 4)

                Text(folderStatusText)
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(model.folderExists ? Color.secondary : SleepTheme.danger)
                    .lineLimit(1)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    private var folderName: String {
        guard let path = model.library.folderPath else { return "未选择" }
        let name = URL(fileURLWithPath: path).lastPathComponent
        return name.isEmpty ? path : name
    }

    private var folderStatusText: String {
        if !model.folderExists { return "文件夹不可用" }
        if model.isScanning { return "正在扫描…" }
        if let date = model.lastScanDate {
            return "\(model.clips.count) 个片段 · \(SleepFormat.shortClock(date))"
        }
        return "\(model.clips.count) 个片段"
    }

    // MARK: - 总计

    private var overviewFooter: some View {
        let summaries = model.dayOverviews.filter(\.isAnnotated)
        let total = summaries.reduce(0) { $0 + $1.totalDuration }
        let average = summaries.isEmpty ? 0 : total / Double(summaries.count)

        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: "chart.bar.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(SleepTheme.accent)
                Text("睡眠统计")
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    model.exportCSV()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 9, weight: .bold))
                        Text("导出 CSV")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(SleepTheme.accent)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("把全部睡眠记录导出为 CSV 表格")
            }

            if summaries.isEmpty {
                Text("标注后这里会显示已统计天数和平均睡眠时长")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("已统计 \(summaries.count) 天 · 平均 \(SleepFormat.duration(average))")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text("按睡眠日汇总：前一天的午睡 + 当晚整夜睡眠")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
    }
}

// MARK: - 睡眠日列表行

struct DayRow: View {
    let summary: DaySummary
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovering = false

    private var window: SleepDayWindow { summary.window }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(SleepFormat.dayTitle(window))
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(isSelected ? Color.white : Color.primary)
                    if window.isCurrent() {
                        Text("当前")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(
                                Capsule().fill(isSelected ? Color.white.opacity(0.22) : SleepTheme.accent.opacity(0.14))
                            )
                            .foregroundStyle(isSelected ? Color.white : SleepTheme.accent)
                    }
                    Spacer(minLength: 2)
                    if summary.isAnnotated {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(isSelected ? Color.white : SleepTheme.accent)
                    }
                }
                statusLine
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(backgroundStyle)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(isSelected ? Color.white.opacity(0.18) : Color.primary.opacity(isHovering ? 0.08 : 0), lineWidth: 1)
            )
            .shadow(color: isSelected ? SleepTheme.accent.opacity(0.28) : .clear, radius: 7, x: 0, y: 3)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var backgroundStyle: AnyShapeStyle {
        if isSelected {
            return AnyShapeStyle(SleepTheme.accentGradient)
        }
        return AnyShapeStyle(Color.primary.opacity(isHovering ? 0.06 : 0.035))
    }

    @ViewBuilder
    private var statusLine: some View {
        if summary.isAnnotated {
            HStack(spacing: 4) {
                Image(systemName: "moon.fill")
                    .font(.system(size: 8.5, weight: .bold))
                Text("共 \(SleepFormat.duration(summary.totalDuration)) · \(summary.episodes.count) 段")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            .foregroundStyle(isSelected ? Color.white.opacity(0.9) : SleepTheme.accent)
        } else if summary.hasRecordings {
            Text("未标注 · 录像 \(SleepFormat.duration(summary.recordedDuration))")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(isSelected ? Color.white.opacity(0.78) : Color.secondary)
        } else {
            Text("未标注 · 没有录像")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(isSelected ? Color.white.opacity(0.68) : Color.secondary.opacity(0.72))
        }
    }
}
