/**
 * [INPUT]: 首页或快速启动的搜索词。TimeConversion 接收时间命令，UnitConversion 接收数字后的单位短语。
 * [OUTPUT]: QuickCalculation.result 区分算式、单位和时间。evaluate 给出回车复制的文本。未加命令的日期留给搜索。
 * [POS]: 两个搜索入口共用的本地计算器。每次解析独立完成，不执行脚本、不保存输入。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

enum CalculationResult: Equatable {
    case number(String)
    case unit(String)
    case time(TimeConversion)

    var value: String {
        switch self {
        case .number(let value), .unit(let value): value
        case .time(let time): time.value
        }
    }
}

struct QuickCalculation {
    private static let locale = Locale(identifier: "en_US_POSIX")
    private var rest: Substring
    private var calculated = false

    static func evaluate(_ text: String) -> String? {
        result(for: text)?.value
    }

    static func result(for text: String) -> CalculationResult? {
        guard !text.isEmpty, text.unicodeScalars.prefix(257).count <= 256,
              text.contains(where: \.isNumber) else { return nil }
        let input = text.folding(options: .widthInsensitive, locale: locale)
            .replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "÷", with: "/")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if input.first?.isLetter == true {
            return TimeConversion.parse(input).map(CalculationResult.time)
        }
        var parser = QuickCalculation(rest: input[...])
        let explicit = parser.take("=")
        guard explicit || !looksLikeDate(parser.rest), var result = parser.expression(depth: 0),
              !result.isNaN else { return nil }
        if !parser.rest.isEmpty {
            if parser.rest.hasPrefix("px") || parser.rest.hasPrefix("像素") {
                return parser.pixels(result).map(CalculationResult.unit)
            }
            return UnitConversion.convert(result, suffix: parser.rest).map(CalculationResult.unit)
        }
        guard parser.calculated else { return nil }
        return .number(result == 0 ? "0" : NSDecimalString(&result, locale))
    }

    // MARK: - 像素只支持乘除单个比例。换算为物理长度还需要像素密度。
    private mutating func pixels(_ count: Decimal) -> String? {
        rest.removeFirst(2)
        skipSpaces()
        guard let op = rest.first, op == "*" || op == "/" else { return nil }
        rest.removeFirst()
        guard let factor = factor(depth: 0), rest.isEmpty,
              let value = Self.combine(count, op, factor) else { return nil }
        return UnitConversion.format(value, unit: "px")
    }

    // MARK: - 带四位年份的日期留给搜索。相同符号组成的三段数字才视作日期。
    private static func looksLikeDate(_ text: Substring) -> Bool {
        let compact = text.filter { !$0.isWhitespace }
        guard let separator = compact.first(where: { $0 == "/" || $0 == "-" }) else { return false }
        let parts = compact.split(separator: separator, omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }),
              parts[1].count <= 2, let middle = Int(parts[1]) else { return false }
        if parts[0].count == 4, parts[2].count <= 2, let day = Int(parts[2]) {
            return (1...12).contains(middle) && (1...31).contains(day)
        }
        if parts[2].count == 4, parts[0].count <= 2, let first = Int(parts[0]) {
            return (1...12).contains(min(first, middle)) && (1...31).contains(max(first, middle))
        }
        return false
    }

    // MARK: - 同级从左向右。右侧只提前计算优先级更高的运算。
    private mutating func expression(depth: Int, minimum: Int = 1) -> Decimal? {
        guard var value = factor(depth: depth) else { return nil }
        while let op = rest.first, "+-*/".contains(op) {
            let priority = (op == "+" || op == "-") ? 1 : 2
            guard priority >= minimum else { break }
            rest.removeFirst()
            guard let next = expression(depth: depth, minimum: priority + 1),
                  let result = Self.combine(value, op, next) else { return nil }
            calculated = true
            value = result
        }
        return value
    }

    private mutating func factor(depth: Int) -> Decimal? {
        let negative = take("-")
        if !negative { _ = take("+") }
        var value: Decimal
        if take("(") {
            guard depth < 16, let inner = expression(depth: depth + 1), take(")") else { return nil }
            value = inner
        } else {
            guard let literal = number() else { return nil }
            value = literal
        }
        if take("%") {
            guard let fraction = Self.combine(value, "/", 100) else { return nil }
            calculated = true
            value = fraction
            skipSpaces()
        }
        return negative ? -value : value
    }

    private mutating func number() -> Decimal? {
        let whole = rest.prefix { $0.isASCII && $0.isNumber }
        rest = rest[whole.endIndex...]
        var literal = whole.isEmpty ? "0" : String(whole)
        var digits = whole.count
        if rest.first == "." {
            rest.removeFirst()
            let fraction = rest.prefix { $0.isASCII && $0.isNumber }
            guard !fraction.isEmpty else { return nil }
            rest = rest[fraction.endIndex...]
            literal += "." + String(fraction)
            digits += fraction.count
        }
        guard (1...38).contains(digits) else { return nil }
        return Decimal(string: literal, locale: Self.locale)
    }

    private mutating func skipSpaces() {
        while rest.first?.isWhitespace == true { rest.removeFirst() }
    }

    private mutating func take(_ symbol: Character) -> Bool {
        skipSpaces()
        guard rest.first == symbol else { return false }
        rest.removeFirst()
        return true
    }

    private static func combine(_ first: Decimal, _ op: Character, _ second: Decimal) -> Decimal? {
        guard op != "/" || second != 0 else { return nil }
        var lhs = first, rhs = second, result = Decimal()
        let status = switch op {
        case "+": NSDecimalAdd(&result, &lhs, &rhs, .plain)
        case "-": NSDecimalSubtract(&result, &lhs, &rhs, .plain)
        case "*": NSDecimalMultiply(&result, &lhs, &rhs, .plain)
        default: NSDecimalDivide(&result, &lhs, &rhs, .plain)
        }
        guard status == .noError || status == .lossOfPrecision else { return nil }
        return result
    }
}
