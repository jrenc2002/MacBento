/**
 * [INPUT]: 依赖 DDC 校验和、显示器分段返回的能力声明。
 * [OUTPUT]: 提供 DDCCapabilities 原文、型号、协议版本、控制码、输入列表和 DDCInput 接口名称。
 * [POS]: Hardware 的能力解析边界。只列设备明确声明的输入，原始报文供诊断。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct DDCCapabilities {
    let raw: String
    let model: String?
    let version: String?
    let codes: [UInt8]
    let inputs: [UInt16]

    // --- 每段最多 32 字节。空段结尾。读缓冲区末尾的填充不计入校验。 ---
    static let replySize = 38

    static func request(offset: UInt16) -> [UInt8] {
        DDC.packet([0x83, 0xF3, UInt8(offset >> 8), UInt8(truncatingIfNeeded: offset)])
    }

    static func fragment(_ bytes: [UInt8], offset: UInt16) throws -> [UInt8] {
        guard (6...replySize).contains(bytes.count), bytes[0] == DDC.target,
              bytes[1] & 0x80 != 0, bytes[2] == 0xE3,
              UInt16(bytes[3]) << 8 | UInt16(bytes[4]) == offset else { throw HardwareError.noReply }
        let size = Int(bytes[1] & 0x7F) + 3
        guard (6...bytes.count).contains(size),
              bytes.prefix(size).reduce(UInt8(0x50), ^) == 0 else { throw HardwareError.noReply }
        return Array(bytes[5..<(size - 1)])
    }

    static func fetch(_ read: (UInt16) async throws -> [UInt8]) async throws -> Self {
        var bytes: [UInt8] = []
        // 限制异常设备连续返回非空数据时的占用时间。
        for _ in 0..<128 {
            try Task.checkCancellation()
            let part = try await read(UInt16(bytes.count))
            guard part.count <= 32 else { throw HardwareError.noReply }
            bytes += part.prefix { $0 != 0 }
            if part.isEmpty || part.contains(0) {
                guard !bytes.isEmpty, let text = String(bytes: bytes, encoding: .ascii) else {
                    throw HardwareError.noReply
                }
                return try Self(raw: text)
            }
        }
        throw HardwareError.noReply
    }

    // --- 只解析当前层的字段。例：14(01 02) 中的 01 和 02 不是控制码。 ---
    init(raw: String) throws {
        self.raw = raw
        var source = raw.trimmingCharacters(in: .whitespacesAndNewlines)[...]
        if source.first == "(", source.last == ")" { source = source.dropFirst().dropLast() }
        let fields = try Self.fields(in: source)
        guard !fields.isEmpty else { throw HardwareError.noReply }
        model = fields.first { $0.0 == "model" }?.1
        version = fields.first { $0.0 == "mccs_ver" }?.1
        var codes: [UInt8] = []
        var inputs: [UInt16] = []
        for (name, list) in fields where name == "vcp" {
            guard let list else { continue }
            for (item, options) in try Self.fields(in: list[...]) {
                guard item.count == 2, let code = UInt8(item, radix: 16) else { continue }
                if !codes.contains(code) { codes.append(code) }
                guard code == DDCFeature.input.rawValue, let options else { continue }
                for token in options.split(whereSeparator: { $0.isWhitespace }) {
                    guard token.count == 2, let value = UInt16(token, radix: 16),
                          value > 0, !inputs.contains(value) else { continue }
                    inputs.append(value)
                }
            }
        }
        self.codes = codes
        self.inputs = inputs
    }

    private static func fields(in source: Substring) throws -> [(String, String?)] {
        var remaining = source
        var result: [(String, String?)] = []
        while !remaining.isEmpty {
            remaining = remaining.drop(while: { $0.isWhitespace })
            if remaining.isEmpty { break }
            let key = remaining.prefix { !$0.isWhitespace && $0 != "(" && $0 != ")" }
            guard !key.isEmpty else { throw HardwareError.noReply }
            remaining = remaining.dropFirst(key.count).drop(while: { $0.isWhitespace })
            var value: String?
            if remaining.first == "(" {
                remaining.removeFirst()
                var depth = 1
                let content = remaining.prefix {
                    if $0 == "(" { depth += 1 }
                    if $0 == ")" { depth -= 1 }
                    return depth > 0
                }
                guard depth == 0 else { throw HardwareError.noReply }
                remaining = remaining.dropFirst(content.count + 1)
                value = content.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            result.append((key.lowercased(), value))
        }
        return result
    }
}

enum DDCInput {
    static let standard: [UInt16] = [0x0F, 0x10, 0x11, 0x12, 3, 4, 1, 2]

    static func name(_ code: UInt16) -> String {
        switch code {
        case 1, 2: return "VGA \(code)"
        case 3, 4: return "DVI \(code - 2)"
        case 5, 6: return "复合视频 \(code - 4)"
        case 7, 8: return "S-Video \(code - 6)"
        case 9...11: return "电视 \(code - 8)"
        case 12...14: return "分量视频 \(code - 11)"
        case 15, 16: return "DisplayPort \(code - 14)"
        case 17, 18: return "HDMI \(code - 16)"
        default: return String(format: "接口 0x%02X", code)
        }
    }
}
