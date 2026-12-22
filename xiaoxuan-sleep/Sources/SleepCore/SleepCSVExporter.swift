import Foundation

/// 把睡眠记录导出为带 BOM 的 UTF-8 CSV（方便直接用 Excel / Numbers 打开）。
public enum SleepCSVExporter {
    public static func makeCSV(episodes: [SleepEpisode], calendar: Calendar = .current) -> String {
        let sorted = episodes.sorted { $0.start < $1.start }
        let grouped = Dictionary(grouping: sorted) { SleepCalendar.window(containing: $0.start, calendar: calendar) }
        let windows = grouped.keys.sorted { $0.start < $1.start }

        var lines: [String] = []
        lines.append("每日汇总")
        lines.append("睡眠日,睡眠段数,总睡眠时长（分钟）,总睡眠时长,最早入睡,最晚醒来")
        for window in windows {
            let summary = DaySummary.make(window: window, clips: [], episodes: grouped[window] ?? [])
            lines.append([
                csvField(SleepFormat.dateKey(window.start, calendar: calendar)),
                String(summary.episodes.count),
                minutesField(summary.totalDuration),
                csvField(SleepFormat.duration(summary.totalDuration)),
                csvField(SleepFormat.fullDateTime(summary.earliestBedtime ?? window.start, calendar: calendar)),
                csvField(SleepFormat.fullDateTime(summary.latestWakeTime ?? window.end, calendar: calendar))
            ].joined(separator: ","))
        }

        lines.append("")
        lines.append("睡眠明细")
        lines.append("睡眠日,入睡时间,醒来时间,是否跨自然日,睡眠时长（分钟）,睡眠时长")
        for episode in sorted {
            let window = SleepCalendar.window(containing: episode.start, calendar: calendar)
            let crosses = episode.crossesMidnight(calendar: calendar) ? "是" : "否"
            lines.append([
                csvField(SleepFormat.dateKey(window.start, calendar: calendar)),
                csvField(SleepFormat.fullDateTime(episode.start, calendar: calendar)),
                csvField(SleepFormat.fullDateTime(episode.end, calendar: calendar)),
                crosses,
                minutesField(episode.duration),
                csvField(SleepFormat.duration(episode.duration))
            ].joined(separator: ","))
        }

        return "\u{FEFF}" + lines.joined(separator: "\n") + "\n"
    }

    private static func minutesField(_ interval: TimeInterval) -> String {
        String(format: "%.1f", max(0, interval) / 60)
    }

    private static func csvField(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }
}
