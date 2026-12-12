/**
 * [INPUT]: 接收全局只读参数和 Advanced 模块的一次 LidReading 快照。
 * [OUTPUT]: LidCommand 输出诊断 JSON 或按参数顺序输出角度与合盖状态。
 * [POS]: 仅负责脚本格式。合盖判断由 LidReading 统一完成，未知状态不转换为开盖。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

enum LidCommand: Equatable {
    enum Field: String { case angle = "lidangle", closed = "lidclosed" }
    enum Unavailable: String, LocalizedError {
        case reading = "无法读取上盖传感器。Lid readings unavailable."
        case angle = "无法读取铰链角度。Hinge angle unavailable."
        case closed = "无法确定上盖状态。Lid state unknown."
        var errorDescription: String? { rawValue }
    }

    case report
    case values([Field])

    init?(_ arguments: [String]) {
        guard arguments.first == "get", arguments.count > 1 else { return nil }
        var fields = [Field]()
        for token in arguments.dropFirst() {
            guard token.hasPrefix("-"),
                  let field = Field(rawValue: token.dropFirst(token.hasPrefix("--") ? 2 : 1).lowercased())
            else { return nil }
            fields.append(field)
        }
        self = .values(fields)
    }

    func output(_ reading: LidReading) throws -> String {
        switch self {
        case .report:
            guard reading.angle != nil || reading.powerClosed != nil else { throw Unavailable.reading }
            let fields: [String: Any] = [
                "angle": reading.angle as Any, "closed": reading.closed as Any,
                "powerClosed": reading.powerClosed as Any, "sleepDisabled": reading.sleepDisabled as Any
            ]
            let data = try JSONSerialization.data(withJSONObject: fields, options: .sortedKeys)
            return String(decoding: data, as: UTF8.self)
        case .values(let fields):
            return try fields.map { field in
                switch field {
                case .angle:
                    guard let angle = reading.angle else { throw Unavailable.angle }
                    return String(angle)
                case .closed:
                    guard let closed = reading.closed else { throw Unavailable.closed }
                    return closed ? "on" : "off"
                }
            }.joined(separator: ",")
        }
    }
}
