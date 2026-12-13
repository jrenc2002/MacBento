/**
 * [INPUT]: QuickCalculation 已限长并转为半角的搜索词。显式时间命令才读取时区并解析时间戳或日期。
 * [OUTPUT]: TimeConversion 用整数毫秒生成本地时间、UTC、Unix 秒和毫秒，保留输入方向以选择回车复制值。
 * [POS]: Launcher 的离线时间换算。Calendar 核验日历和夏令时边界，不读取当前时间、不启动定时器。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct TimeConversion: Equatable {
    enum Field: String, CaseIterable {
        case local = "本地时间"
        case utc = "UTC"
        case seconds = "Unix 秒"
        case milliseconds = "Unix 毫秒"
    }

    let local: String
    let utc: String
    let seconds: String
    let milliseconds: String
    let primary: Field
    var value: String { self[primary] }

    subscript(field: Field) -> String {
        switch field {
        case .local: local
        case .utc: utc
        case .seconds: seconds
        case .milliseconds: milliseconds
        }
    }

    static func parse(_ input: String, localTimeZone: TimeZone? = nil) -> Self? {
        let parts = input.split(maxSplits: 1, whereSeparator: \.isWhitespace)
        guard parts.count == 2 else { return nil }
        switch parts[0].lowercased() {
        case "时间", "时间戳", "time", "unix": break
        default: return nil
        }
        let zone = localTimeZone ?? .current
        let stamp = timestamp(parts[1])
        guard let total = stamp ?? date(parts[1], zone: zone) else { return nil }
        return Self(total, zone: zone, fromTimestamp: stamp != nil)
    }

    // MARK: - 默认按秒解析。13 位是毫秒，其他长数字必须写单位。
    private static let numberPattern = #/([+-]?)([0-9]{1,15})(?:\.([0-9]{1,3}))?(?: *(s|ms|秒|毫秒))?/#
    private static func timestamp(_ text: Substring) -> Int64? {
        guard let match = text.wholeMatch(of: numberPattern) else { return nil }
        let (_, sign, digits, fraction, unit) = match.output
        guard let amount = Int64(digits) else { return nil }
        let signed: Int64 = sign == "-" ? -1 : 1
        if unit == "ms" || unit == "毫秒" || (unit == nil && digits.count == 13) {
            return fraction == nil ? signed * amount : nil
        }
        guard digits.count <= (unit == nil ? 10 : 12) else { return nil }
        return signed * (amount * 1000 + milliseconds(fraction))
    }

    private static func milliseconds(_ fraction: Substring?) -> Int64 {
        guard let fraction, let value = Int64(fraction) else { return 0 }
        return value * (fraction.count == 1 ? 100 : fraction.count == 2 ? 10 : 1)
    }

    // MARK: - 缺少偏移量时按本地时间解释。夏令时跳过或重复的时刻需写明偏移量。
    private static let datePattern = #/([0-9]{4})-([0-9]{2})-([0-9]{2})[T ]([0-9]{2}):([0-9]{2}):([0-9]{2})(?:\.([0-9]{1,3}))?(?: ?(Z|[+-][0-9]{2}:[0-9]{2}(?::[0-9]{2})?))?/#
    private static func date(_ text: Substring, zone: TimeZone) -> Int64? {
        guard let match = text.wholeMatch(of: datePattern) else { return nil }
        let (_, year, month, day, hour, minute, second, fraction, offset) = match.output
        var calendar = Calendar(identifier: .iso8601)
        if let offset {
            guard let explicit = timeZone(offset) else { return nil }
            calendar.timeZone = explicit
        } else {
            calendar.timeZone = zone
        }
        let fields = DateComponents(year: Int(year), month: Int(month), day: Int(day),
                                    hour: Int(hour), minute: Int(minute), second: Int(second))
        guard fields.isValidDate(in: calendar), let date = calendar.date(from: fields) else { return nil }
        if offset == nil {
            let last = calendar.nextDate(after: date.addingTimeInterval(-1), matching: fields,
                                         matchingPolicy: .strict, repeatedTimePolicy: .last)
            guard last == date else { return nil }
        }
        return Int64(date.timeIntervalSince1970) * 1000 + milliseconds(fraction)
    }

    private static func timeZone(_ offset: Substring) -> TimeZone? {
        if offset == "Z" { return .gmt }
        let parts = offset.dropFirst().split(separator: ":").compactMap { Int($0) }
        guard parts.count >= 2, parts.dropFirst().allSatisfy({ $0 < 60 }) else { return nil }
        let seconds = parts[0] * 3600 + parts[1] * 60 + (parts.count == 3 ? parts[2] : 0)
        return TimeZone(secondsFromGMT: seconds * (offset.first == "-" ? -1 : 1))
    }

    // MARK: - 负数向下取整后再拼接毫秒，避免浮点舍入跨秒。
    private init?(_ total: Int64, zone: TimeZone, fromTimestamp: Bool) {
        let remainder = (total % 1000 + 1000) % 1000
        let date = Date(timeIntervalSince1970: TimeInterval((total - remainder) / 1000))
        let fraction = remainder == 0 ? "" : String(format: ".%03d", Int(remainder))
        guard let clock = Self.clock(date, zone, separator: " "),
              let universal = Self.clock(date, .gmt, separator: "T") else { return nil }
        let offset = zone.secondsFromGMT(for: date)
        let sign = offset < 0 ? "-" : "+"
        var suffix = String(format: "%02d:%02d", abs(offset) / 3600, abs(offset) / 60 % 60)
        if offset % 60 != 0 { suffix += String(format: ":%02d", abs(offset) % 60) }
        local = clock + fraction + " " + sign + suffix
        utc = universal + fraction + "Z"
        seconds = (total < 0 ? "-" : "") + String(abs(total) / 1000)
            + (remainder == 0 ? "" : String(format: ".%03d", Int(abs(total) % 1000)))
        milliseconds = String(total)
        primary = fromTimestamp ? .local : (remainder == 0 ? .seconds : .milliseconds)
    }

    private static func clock(_ date: Date, _ zone: TimeZone, separator: String) -> String? {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.era, .year, .month, .day, .hour, .minute, .second], from: date)
        guard parts.era == 1, let year = parts.year, (1...9999).contains(year),
              let month = parts.month, let day = parts.day, let hour = parts.hour,
              let minute = parts.minute, let second = parts.second else { return nil }
        return String(format: "%04d-%02d-%02d", year, month, day) + separator
            + String(format: "%02d:%02d:%02d", hour, minute, second)
    }
}
