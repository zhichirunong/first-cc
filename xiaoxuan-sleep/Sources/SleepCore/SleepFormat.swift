import Foundation

/// 界面与导出共用的时间、时长格式化。
public enum SleepFormat {
    private static let weekdayNames = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]

    /// 例如 "9小时37分"、"45分钟"、"9小时"、"12秒"。
    public static func duration(_ interval: TimeInterval) -> String {
        let totalSeconds = max(0, Int(interval.rounded()))
        if totalSeconds < 60 {
            return "\(totalSeconds)秒"
        }
        let totalMinutes = totalSeconds / 60
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 {
            return minutes > 0 ? "\(hours)小时\(minutes)分" : "\(hours)小时"
        }
        return "\(minutes)分钟"
    }

    /// "HH:mm:ss"
    public static func clock(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.hour, .minute, .second], from: date)
        return String(format: "%02d:%02d:%02d", c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
    }

    /// "HH:mm"
    public static func shortClock(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    /// 例如 "12月21日 周日"（基于睡眠日开始时刻的日历日期）。
    public static func dayTitle(_ window: SleepDayWindow, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.month, .day, .weekday], from: window.start)
        let weekday = weekdayNames[((c.weekday ?? 1) - 1 + 7) % 7]
        return "\(c.month ?? 0)月\(c.day ?? 0)日 \(weekday)"
    }

    /// 例如 "12月21日 12:00 – 12月22日 12:00"。
    public static func windowRange(_ window: SleepDayWindow, calendar: Calendar = .current) -> String {
        let s = calendar.dateComponents([.month, .day, .hour, .minute], from: window.start)
        let e = calendar.dateComponents([.month, .day, .hour, .minute], from: window.end)
        return String(
            format: "%d月%d日 %02d:%02d – %d月%d日 %02d:%02d",
            s.month ?? 0, s.day ?? 0, s.hour ?? 0, s.minute ?? 0,
            e.month ?? 0, e.day ?? 0, e.hour ?? 0, e.minute ?? 0
        )
    }

    /// 相对睡眠日锚点日期的钟点；不在同一天时加「次日」或「M/d」前缀。
    public static func dayAwareTime(
        _ date: Date,
        in window: SleepDayWindow,
        calendar: Calendar = .current,
        withSeconds: Bool = false
    ) -> String {
        let time = withSeconds ? clock(date, calendar: calendar) : shortClock(date, calendar: calendar)
        if calendar.isDate(date, inSameDayAs: window.start) {
            return time
        }
        if calendar.isDate(date, inSameDayAs: window.end) {
            return "次日 \(time)"
        }
        let c = calendar.dateComponents([.month, .day], from: date)
        return "\(c.month ?? 0)/\(c.day ?? 0) \(time)"
    }

    /// "2026-12-21 21:35:20"
    public static func fullDateTime(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(
            format: "%04d-%02d-%02d %02d:%02d:%02d",
            c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0, c.second ?? 0
        )
    }

    /// "2026-12-21"
    public static func dateKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }


    /// 片段时长：例如 "1小时02分"、"35分12秒"。
    public static func clipDuration(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval.rounded()))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d小时%02d分", hours, minutes)
        }
        if minutes > 0 {
            return String(format: "%d分%02d秒", minutes, seconds)
        }
        return "\(seconds)秒"
    }
}
