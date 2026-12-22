import Foundation

public struct ClipStartResolution: Equatable, Sendable {
    public let start: Date
    public let source: ClipStartSource

    public init(start: Date, source: ClipStartSource) {
        self.start = start
        self.source = source
    }
}

/// 推断一段录像的真实开始时间。
///
/// 优先级：手动校时 > 文件名中的日期时间 > 视频内嵌创建时间 > 文件修改时间减去时长 > 文件创建时间。
/// 具体文件名规则取决于米家导出 / NAS 转存的命名方式，可在界面的「校时」里修正。
public enum ClipTimeResolver {
    public static let earliestPlausibleDate: Date = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar.date(from: DateComponents(year: 2015, month: 1, day: 1))!
    }()

    public static func resolve(
        fileName: String,
        metadataDate: Date?,
        fileCreationDate: Date?,
        fileModificationDate: Date?,
        duration: TimeInterval,
        manualStart: Date? = nil,
        globalOffset: TimeInterval = 0,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> ClipStartResolution {
        func shifted(_ date: Date) -> Date {
            date.addingTimeInterval(globalOffset)
        }

        if let manualStart {
            return ClipStartResolution(start: shifted(manualStart), source: .manual)
        }
        if let fromName = parseFileName(fileName, now: now, calendar: calendar) {
            return ClipStartResolution(start: shifted(fromName), source: .filename)
        }
        if let metadataDate, isPlausible(metadataDate, now: now) {
            return ClipStartResolution(start: shifted(metadataDate), source: .metadata)
        }
        if let modification = fileModificationDate, duration > 0, duration.isFinite {
            let estimated = modification.addingTimeInterval(-duration)
            if isPlausible(estimated, now: now) {
                return ClipStartResolution(start: shifted(estimated), source: .fileSystem)
            }
        }
        if let creation = fileCreationDate, isPlausible(creation, now: now) {
            return ClipStartResolution(start: shifted(creation), source: .fileSystem)
        }
        if let modification = fileModificationDate, isPlausible(modification, now: now) {
            return ClipStartResolution(start: shifted(modification), source: .fileSystem)
        }
        return ClipStartResolution(start: shifted(now), source: .fileSystem)
    }

    /// 时间是否落在合理范围（2015 年至当前时间之后 2 天），用于过滤摄像头重置后的 1970 年等错误时间。
    public static func isPlausible(_ date: Date, now: Date) -> Bool {
        date >= earliestPlausibleDate && date <= now.addingTimeInterval(2 * 86_400)
    }

    // MARK: - 文件名解析

    // 20261221_213500 / 2026-12-21 21-35-00 / 2026.12.21_21.35 / 20261221213500 等
    private static let calendarPattern = try! NSRegularExpression(
        pattern: #"(?<!\d)(20\d{2})[-_.]?(0[1-9]|1[0-2])[-_.]?(0[1-9]|[12]\d|3[01])[-_. T]?([01]\d|2[0-3])[-_.:]?([0-5]\d)(?:[-_.:]?([0-5]\d))?(?!\d)"#
    )

    // 10 位秒级或 13 位毫秒级 Unix 时间戳
    private static let epochPattern = try! NSRegularExpression(
        pattern: #"(?<!\d)([12]\d{12}|[12]\d{9})(?!\d)"#
    )

    public static func parseFileName(
        _ fileName: String,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Date? {
        let base = (fileName as NSString).lastPathComponent
        let name = (base as NSString).deletingPathExtension
        let range = NSRange(name.startIndex..<name.endIndex, in: name)

        for match in calendarPattern.matches(in: name, range: range) {
            guard let date = dateFromCalendarMatch(match, in: name, calendar: calendar) else { continue }
            if isPlausible(date, now: now) {
                return date
            }
        }

        for match in epochPattern.matches(in: name, range: range) {
            guard
                match.numberOfRanges > 1,
                let tokenRange = Range(match.range(at: 1), in: name)
            else { continue }
            let digits = name[tokenRange]
            guard let value = TimeInterval(digits) else { continue }
            let seconds = digits.count >= 12 ? value / 1000 : value
            let date = Date(timeIntervalSince1970: seconds)
            if isPlausible(date, now: now) {
                return date
            }
        }
        return nil
    }

    private static func dateFromCalendarMatch(
        _ match: NSTextCheckingResult,
        in text: String,
        calendar: Calendar
    ) -> Date? {
        func component(_ index: Int) -> Int? {
            guard index < match.numberOfRanges, let range = Range(match.range(at: index), in: text) else {
                return nil
            }
            return Int(text[range])
        }
        guard
            let year = component(1),
            let month = component(2),
            let day = component(3),
            let hour = component(4),
            let minute = component(5)
        else { return nil }
        let second = component(6) ?? 0
        let components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        guard let date = calendar.date(from: components) else { return nil }
        // 排除 2 月 31 日这类被 Calendar 自动进位的非法日期。
        let check = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        guard
            check.year == year, check.month == month, check.day == day,
            check.hour == hour, check.minute == minute, check.second == second
        else { return nil }
        return date
    }
}
