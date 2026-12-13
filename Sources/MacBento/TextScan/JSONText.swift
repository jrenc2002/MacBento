/**
 * [INPUT]: 接收通过大小检查的 UTF-8 纯文本与 JSON 操作。按 Unicode 标量扫描语法。
 * [OUTPUT]: JSONText 只增删字符串以外的空白。校验时保留原文。首个语法错误报告行列。
 * [POS]: PlainTextActions 的本地转换。逐段复用原文，避免字典重排、同名键覆盖与数字舍入。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct JSONText {
    private let input: String.UnicodeScalarView
    private let action: PlainTextAction
    private var index: String.Index
    private var steps = 0
    private var output = ""

    init(_ source: String, action: PlainTextAction) {
        input = source.unicodeScalars
        index = input.startIndex
        self.action = action
    }

    mutating func render() throws -> String {
        try value(depth: 0)
        try skipSpaces()
        guard current == nil else { throw issue("值后还有多余内容。") }
        return action == .jsonCheck ? String(input) : output
    }

    // MARK: - 结构符号和原始字面量共用同一输出上限。校验不建立副本。
    private var current: Unicode.Scalar? { index == input.endIndex ? nil : input[index] }

    private mutating func advance() throws {
        input.formIndex(after: &index)
        steps += 1
        if steps.isMultiple(of: 4096) { try Task.checkCancellation() }
    }

    private mutating func take(_ symbol: Unicode.Scalar) throws -> Bool {
        guard current == symbol else { return false }
        try advance()
        return true
    }

    private mutating func skipSpaces() throws {
        while let c = current, c == " " || c == "\t" || c == "\r" || c == "\n" { try advance() }
    }

    private mutating func copy(from start: String.Index) throws {
        guard action != .jsonCheck else { return }
        output.unicodeScalars.append(contentsOf: input[start..<index])
        try PlainTextActions.checkSize(output)
    }

    private mutating func punctuation(_ symbol: Unicode.Scalar) throws {
        let start = index
        guard try take(symbol) else { throw issue("需要“\(symbol)”。") }
        try copy(from: start)
    }

    private mutating func newline(_ depth: Int) throws {
        guard action == .jsonPretty else { return }
        output.append("\n")
        output.append(contentsOf: repeatElement(" ", count: 2 * depth))
        try PlainTextActions.checkSize(output)
    }

    private mutating func value(depth: Int) throws {
        try skipSpaces()
        let start = index
        guard let c = current else { throw issue("缺少值。") }
        switch c {
        case "{", "[":
            guard depth < 128 else { throw issue("嵌套上限为 128 层。") }
            try collection(object: c == "{", depth: depth)
            return
        case "\"": try string()
        case "t", "f", "n":
            let word = c == "t" ? "true" : c == "f" ? "false" : "null"
            for letter in word.unicodeScalars {
                guard try take(letter) else { throw issue("应为 \(word)。") }
            }
        case "-", "0"..."9": try number()
        default: throw issue("需要 JSON 值。")
        }
        try copy(from: start)
    }

    private mutating func collection(object: Bool, depth: Int) throws {
        let close: Unicode.Scalar = object ? "}" : "]"
        try punctuation(object ? "{" : "[")
        try skipSpaces()
        if current != close {
            while true {
                try newline(depth + 1)
                if object {
                    let start = index
                    try string()
                    try copy(from: start)
                    try skipSpaces()
                    try punctuation(":")
                    if action == .jsonPretty { output.append(" ") }
                }
                try value(depth: depth + 1)
                try skipSpaces()
                guard current == "," else { break }
                try punctuation(",")
                try skipSpaces()
            }
            try newline(depth)
        }
        try punctuation(close)
    }

    // MARK: - 不将数字转换为浮点数。只检查符号、前导零、小数和指数。
    private mutating func number() throws {
        _ = try take("-")
        if try !take("0") { try digits() }
        if try take(".") { try digits() }
        if current == "e" || current == "E" {
            try advance()
            if current == "+" || current == "-" { try advance() }
            try digits()
        }
    }

    private mutating func digits() throws {
        let start = index
        while let c = current, ("0"..."9").contains(c) { try advance() }
        guard start != index else { throw issue("缺少数字。") }
    }

    // MARK: - 只接受完整的 Unicode 转义。高代理项后必须紧接低代理项。
    private mutating func string() throws {
        guard try take("\"") else { throw issue("键名须用双引号包围。") }
        while let c = current {
            if try take("\"") { return }
            guard c.value >= 0x20 else { throw issue("字符串内的控制字符必须转义。") }
            guard try take("\\") else { try advance(); continue }
            guard let escape = current else { throw issue("缺少转义字符。") }
            switch escape {
            case "\"", "\\", "/", "b", "f", "n", "r", "t": try advance()
            case "u":
                let first = try codeUnit()
                if (0xD800...0xDBFF).contains(first) {
                    guard try take("\\"), current == "u", (0xDC00...0xDFFF).contains(try codeUnit())
                    else { throw issue("Unicode 转义缺少低代理项。") }
                } else if (0xDC00...0xDFFF).contains(first) {
                    throw issue("Unicode 转义缺少高代理项。")
                }
            default: throw issue("转义字符无效。")
            }
        }
        throw issue("字符串缺少结束引号。")
    }

    private mutating func codeUnit() throws -> UInt16 {
        try advance()
        let start = index
        for _ in 0..<4 {
            guard let c = current, c.properties.isASCIIHexDigit else { throw issue("应为四位十六进制数。") }
            try advance()
        }
        guard let unit = UInt16(String(input[start..<index]), radix: 16) else { throw issue("无效的 Unicode 转义。") }
        return unit
    }

    // MARK: - 只在失败时统计位置。CRLF 算一次换行，列号按完整字符计算。
    private func issue(_ message: String) -> PlainTextIssue {
        var line = 1, column = 1
        for c in String(input[..<index]) {
            if c == "\n" || c == "\r" || c == "\r\n" {
                line += 1
                column = 1
            } else { column += 1 }
        }
        return PlainTextIssue("JSON 第 \(line) 行第 \(column) 列，\(message)")
    }
}
