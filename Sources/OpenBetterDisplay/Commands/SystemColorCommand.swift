/**
 * [INPUT]: 解析独立的全局色彩命令。SystemColor 提供可读状态和写入回读。
 * [OUTPUT]: SystemColorCommand 依次返回夜览、色温与原彩显示，单次只修改一项系统设置。
 * [POS]: 全局命令不接受屏幕选择器。不读取显示模式或访问显示器总线。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

enum SystemColorCommand: Equatable {
    enum Key: String {
        case night = "nightshift", warmth = "nightshiftvalue", tone = "truetone"

        func value(_ state: SystemColor.Snapshot) throws -> String {
            switch self {
            case .night:
                if let enabled = state.night?.enabled { return enabled ? "on" : "off" }
            case .warmth:
                if let value = state.warmth { return String(value) }
            case .tone:
                if let enabled = state.trueTone { return enabled ? "on" : "off" }
            }
            throw HardwareError.unsupported
        }
    }

    case read([Key])
    case toggle(Key)
    case write(Key, Float)

    init?(_ arguments: [String]) {
        guard let operation = arguments.first, ["get", "set", "toggle"].contains(operation),
              arguments.count >= 2 else { return nil }
        var keys = [Key]()
        for flag in arguments.dropFirst() {
            guard flag.hasPrefix("-") else { return nil }
            let fields = flag.dropFirst(flag.hasPrefix("--") ? 2 : 1)
                .split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard let first = fields.first, let key = Key(rawValue: first.lowercased()) else { return nil }
            if operation == "get", fields.count == 1 { keys.append(key); continue }
            guard arguments.count == 2 else { return nil }
            if operation == "toggle", fields.count == 1, key != .warmth {
                self = .toggle(key)
                return
            }
            guard operation == "set", fields.count == 2 else { return nil }
            let text = fields[1]
            if key == .warmth {
                let percent = text.hasSuffix("%")
                guard let number = Float(percent ? text.dropLast() : text) else { return nil }
                let value = percent ? number / 100 : number
                guard (0...1).contains(value) else { return nil }
                self = .write(key, value)
            } else {
                guard text == "on" || text == "off" else { return nil }
                self = .write(key, text == "on" ? 1 : 0)
            }
            return
        }
        self = .read(keys)
    }

    func execute() async throws -> String {
        let system = SystemColor()
        let change: SystemColor.Change
        switch self {
        case let .read(keys):
            let state = await system.read()
            return try keys.map { try $0.value(state) }.joined(separator: ",")
        case let .toggle(key):
            let state = await system.read()
            let enabled = try key.value(state) == "off"
            change = key == .night ? .night(enabled) : .trueTone(enabled)
        case let .write(key, value):
            switch key {
            case .night: change = .night(value == 1)
            case .tone: change = .trueTone(value == 1)
            case .warmth: change = .warmth(value)
            }
        }
        let updated = await system.update(change)
        guard updated.warning == nil, updated.confirms(change) else { throw HardwareError.writeFailed }
        return #"{"confirmed":true}"#
    }
}
