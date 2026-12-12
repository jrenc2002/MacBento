/**
 * [INPUT]: 按运行时签名调用 CoreBrightness 的夜览与原彩显示客户端。
 * [OUTPUT]: SystemColor 返回可读的系统状态。用户操作后重新读取，拒绝猜测不可用的值。
 * [POS]: Color 模块的全局设置接口。串行执行系统调用，不参与单屏分组或退出还原。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation
import ObjectiveC

struct NightShiftStatus: Equatable {
    enum Mode: Int32 { case off = 0, sunset = 1, custom = 2 }

    let enabled: Bool
    let permitsSunset: Bool
    let mode: Mode?
    let interval: Interval?

    struct Interval: Equatable {
        var start: Int
        var end: Int

        var fields: [Int32]? {
            guard (0..<1440).contains(start), (0..<1440).contains(end), start != end else { return nil }
            return [start / 60, start % 60, end / 60, end % 60].map(Int32.init)
        }
    }

    // 三个布尔值、模式、四个时分整数、禁用标志和末尾的可用性标志。
    init?(words: [UInt64]) {
        guard words.count == 5, words[4] & 0xff == 1, words[3] == 0 else { return nil }
        enabled = words[0] & 0xff00 == 0x100
        permitsSunset = words[0] & 0xff0000 == 0x10000
        mode = Mode(rawValue: Int32(truncatingIfNeeded: words[0] >> 32))
        func minutes(_ pair: UInt64) -> Int? {
            let hour = Int(pair & 0xffffffff), minute = Int(pair >> 32)
            guard hour < 24, minute < 60 else { return nil }
            return hour * 60 + minute
        }
        if let start = minutes(words[1]), let end = minutes(words[2]) {
            interval = Interval(start: start, end: end)
        } else { interval = nil }
    }
}

actor SystemColor {
    enum Change {
        case night(Bool), trueTone(Bool), warmth(Float), mode(NightShiftStatus.Mode), interval(NightShiftStatus.Interval)
    }

    struct Snapshot {
        var night: NightShiftStatus?
        var warmth: Float?
        var trueTone: Bool?
        var canSetMode = false
        var canSetInterval = false
        var warning: String?

        func confirms(_ change: Change) -> Bool {
            switch change {
            case let .trueTone(value): return trueTone == value
            case let .night(value): return night?.enabled == value
            case let .warmth(value): return warmth.map { abs($0 - value) < 0.01 } ?? false
            case let .mode(value): return night?.mode == value
            case let .interval(value): return night?.interval == value
            }
        }
    }

    private lazy var blue = Client("CBBlueLightClient")
    private lazy var tone = Client("CBTrueToneClient")

    func read() -> Snapshot {
        var result = Snapshot()
        if let tone, tone.flag("available") == true, tone.method(.enabled) != nil {
            result.trueTone = tone.flag("enabled")
        }
        guard let blue, blue.method(.enabled) != nil else { return result }
        var fields = [UInt64](repeating: 0, count: 5)
        let loaded = fields.withUnsafeMutableBytes { blue.read(.status, into: $0.baseAddress!) }
        guard loaded, let status = NightShiftStatus(words: fields) else { return result }
        result.night = status
        result.canSetMode = blue.method(.mode) != nil
        result.canSetInterval = blue.method(.schedule) != nil
        var strength: Float = 0
        if blue.method(.warmth) != nil, blue.read(.strength, into: &strength), (0...1).contains(strength) {
            result.warmth = strength
        }
        return result
    }

    func update(_ change: Change) async -> Snapshot {
        let before = read()
        let accepted: Bool
        switch change {
        case let .trueTone(value):
            accepted = before.trueTone != nil && tone?.enable(value) == true
        case let .night(value):
            accepted = before.night != nil && blue?.enable(value) == true
        case let .warmth(value):
            accepted = before.warmth != nil && (0...1).contains(value) && blue?.setWarmth(value) == true
        case let .mode(value):
            let allowed = value != .sunset || before.night?.permitsSunset == true
            accepted = before.night?.mode != nil && allowed && blue?.setMode(value.rawValue) == true
        case let .interval(value):
            accepted = before.night?.mode == .custom && blue?.setInterval(value) == true
        }
        if accepted { try? await Task.sleep(for: .milliseconds(200)) }
        var result = read()
        if !accepted { result.warning = "系统拒绝更改。请检查显示器设置。" }
        else if !result.confirms(change) { result.warning = "系统未确认新值。请检查显示器设置。" }
        return result
    }
}

// MARK: - 仅在选择器和签名同时匹配时取得函数指针。

private struct Client {
    private static let framework = dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY)
    let object: NSObject

    init?(_ name: String) {
        guard Self.framework != nil, let type = NSClassFromString(name) as? NSObject.Type else { return nil }
        object = type.init()
    }

    enum Operation: String {
        case enabled = "setEnabled:", status = "getBlueLightStatus:", strength = "getStrength:"
        case warmth = "setStrength:commit:", mode = "setMode:", schedule = "setSchedule:"

        var signature: String {
            switch self {
            case .enabled: return "B20@0:8B16"
            case .status: return "B24@0:8^{?=BBBi{?={?=ii}{?=ii}}QB}16"
            case .strength: return "B24@0:8^f16"
            case .warmth: return "B24@0:8f16B20"
            case .mode: return "B20@0:8i16"
            case .schedule: return "B24@0:8r^{?={?=ii}{?=ii}}16"
            }
        }
    }

    func method(_ operation: Operation) -> IMP? { implementation(operation.rawValue, operation.signature) }

    func read(_ operation: Operation, into buffer: UnsafeMutableRawPointer) -> Bool {
        guard operation == .status || operation == .strength, let imp = method(operation) else { return false }
        let call = unsafeBitCast(imp, to: (@convention(c) (NSObject, Selector, UnsafeMutableRawPointer) -> Bool).self)
        return call(object, NSSelectorFromString(operation.rawValue), buffer)
    }

    private func implementation(_ name: String, _ encoding: String) -> IMP? {
        guard let method = class_getInstanceMethod(type(of: object), NSSelectorFromString(name)),
              let signature = method_getTypeEncoding(method), String(cString: signature) == encoding else { return nil }
        return method_getImplementation(method)
    }

    func flag(_ name: String) -> Bool? {
        guard let imp = implementation(name, "B16@0:8") else { return nil }
        let call = unsafeBitCast(imp, to: (@convention(c) (NSObject, Selector) -> Bool).self)
        return call(object, NSSelectorFromString(name))
    }

    func enable(_ value: Bool) -> Bool {
        guard let imp = method(.enabled) else { return false }
        let call = unsafeBitCast(imp, to: (@convention(c) (NSObject, Selector, Bool) -> Bool).self)
        return call(object, NSSelectorFromString(Operation.enabled.rawValue), value)
    }

    func setWarmth(_ value: Float) -> Bool {
        guard let imp = method(.warmth) else { return false }
        let call = unsafeBitCast(imp, to: (@convention(c) (NSObject, Selector, Float, Bool) -> Bool).self)
        return call(object, NSSelectorFromString(Operation.warmth.rawValue), value, true)
    }

    func setMode(_ value: Int32) -> Bool {
        guard let imp = method(.mode) else { return false }
        let call = unsafeBitCast(imp, to: (@convention(c) (NSObject, Selector, Int32) -> Bool).self)
        return call(object, NSSelectorFromString(Operation.mode.rawValue), value)
    }

    func setInterval(_ value: NightShiftStatus.Interval) -> Bool {
        guard let imp = method(.schedule), let fields = value.fields else { return false }
        let call = unsafeBitCast(imp, to: (@convention(c) (NSObject, Selector, UnsafePointer<Int32>) -> Bool).self)
        return call(object, NSSelectorFromString(Operation.schedule.rawValue), fields)
    }
}
