/**
 * [INPUT]: 接收 json -request 或带 -json 的普通命令。Foundation 解码字符串转义。
 * [OUTPUT]: JSONInput 保留参数次序与请求编号，严格区分无值标记和字符串。
 * [POS]: 在构造原有命令前拒绝重复键与多余参数。只读取两层规定结构，不允许嵌套执行。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct JSONInput {
    enum Issue: String, LocalizedError {
        case malformed = "JSON 格式无效。Malformed JSON."
        case invalid = "命令不受支持或参数无效。Unsupported command or invalid arguments."
        case duplicate = "参数重复。Duplicate parameter."
        var errorDescription: String? { rawValue }
    }

    private(set) var operations = [String]()
    private var parameters = [(key: String, value: String?)]()
    private var request: String?
    private var uuid: String?
    var requestID: String? { request ?? uuid }
    var readback: Bool { operations == ["set", "get"] }
    var names: [String] { parameters.map(\.key) }
    var arguments: [String] {
        Array(operations.prefix(1)) + parameters.map { key, value in
            "-" + key + (value.map { "=" + $0 } ?? "")
        }
    }

    static func handles(_ args: [String]) -> Bool {
        args.first == "json" || args.starts(with: ["--cli", "json"]) || args.contains {
            $0.hasPrefix("-json") || $0.hasPrefix("--json")
        }
    }

    mutating func parse(_ args: [String]) throws {
        let tokens = args.dropFirst(args.first == "--cli" ? 1 : 0)
        if tokens.first == "json" {
            guard tokens.count == 2, let token = tokens.last,
                  token.hasPrefix("-request=") || token.hasPrefix("--request="),
                  let equals = token.firstIndex(of: "=") else { throw Issue.invalid }
            var input = ObjectReader(token[token.index(after: equals)...])
            try input.read(into: &self)
        } else {
            for token in tokens {
                if !token.hasPrefix("-") {
                    guard parameters.isEmpty else { throw Issue.invalid }
                    operations.append(token)
                    continue
                }
                let pieces = token.dropFirst(token.hasPrefix("--") ? 2 : 1)
                    .split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                guard let name = pieces.first else { throw Issue.invalid }
                parameters.append((String(name), pieces.count == 2 ? String(pieces[1]) : nil))
            }
            guard parameters.contains(where: { $0.key.lowercased() == "json" }) else { throw Issue.invalid }
        }

        guard readback || operations == ["get"] || operations == ["set"] || operations == ["toggle"] else {
            throw Issue.invalid
        }
        var seen = Set<String>()
        for (key, value) in parameters {
            // 禁止把键名中的前缀或等号解释成另一个命令参数。
            guard !key.isEmpty, key.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { throw Issue.invalid }
            let name = key.lowercased()
            guard seen.insert(name).inserted else { throw Issue.duplicate }
            if name == "json", value != nil { throw Issue.invalid }
        }
        parameters.removeAll { $0.key.lowercased() == "json" }
    }

    // MARK: - 字典解码会丢弃重复键与书写顺序。只逐项读取请求结构，转义和 Unicode 交给 JSONDecoder。
    private struct ObjectReader {
        var bytes: ArraySlice<UInt8>
        init(_ text: Substring) { bytes = Array(text.utf8)[...] }

        mutating func read(into input: inout JSONInput) throws {
            try expect("{")
            var fields = Set<String>()
            repeat {
                let key = try string()
                guard fields.insert(key).inserted else { throw Issue.duplicate }
                try expect(":")
                switch key {
                case "commands":
                    try expect("[")
                    if take("]") { break }
                    repeat { input.operations.append(try string()) } while take(",")
                    try expect("]")
                case "parameters":
                    try expect("{")
                    if take("}") { break }
                    repeat {
                        let name = try string()
                        try expect(":")
                        if take("n") { // null
                            guard bytes.starts(with: "ull".utf8) else { throw Issue.malformed }
                            bytes = bytes.dropFirst(3)
                            input.parameters.append((name, nil))
                        } else {
                            input.parameters.append((name, try string()))
                        }
                    } while take(",")
                    try expect("}")
                case "requestID": input.request = try string()
                case "uuid": input.uuid = try string()
                default: throw Issue.invalid
                }
            } while take(",")
            try expect("}")
            skipSpace()
            guard bytes.isEmpty else { throw Issue.malformed }
            guard fields.isSuperset(of: ["commands", "parameters"]) else { throw Issue.invalid }
        }

        private mutating func skipSpace() {
            while let next = bytes.first, next == 32 || next == 9 || next == 10 || next == 13 { bytes.removeFirst() }
        }

        private mutating func take(_ byte: Unicode.Scalar) -> Bool {
            skipSpace()
            guard bytes.first == UInt8(ascii: byte) else { return false }
            bytes.removeFirst()
            return true
        }

        private mutating func expect(_ byte: Unicode.Scalar) throws {
            guard take(byte) else { throw Issue.malformed }
        }

        private mutating func string() throws -> String {
            skipSpace()
            let source = bytes
            try expect("\"")
            var escaped = false
            while let next = bytes.popFirst() {
                if escaped { escaped = false }
                else if next == UInt8(ascii: "\\") { escaped = true }
                else if next == UInt8(ascii: "\"") {
                    let raw = Data(source[..<bytes.startIndex])
                    guard let text = try? JSONDecoder().decode(String.self, from: raw) else { throw Issue.malformed }
                    return text
                }
            }
            throw Issue.malformed
        }
    }
}
