/**
 * [INPUT]: 动态读取 DisplayServices 背光接口与 CoreBrightness 按屏返回的亮度状态。
 * [OUTPUT]: 提供 AppleBacklight、自动亮度读写校验和 AppleBrightnessReport 只读报告。
 * [POS]: Hardware 的 Apple 设备边界。只接受系统读数，禁止从滑块百分比推算尼特。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics
import Foundation

struct AppleBrightnessReport: Codable, Equatable {
    let brightness: Double?
    let linearBrightness: Double?
    let autoBrightness: Bool?
    let canSetAutoBrightness: Bool
    let nits: Double?
    let ambientLux: Double?
    let edrHeadroom: Double?

    init(brightness: Double?, linearBrightness: Double?, autoBrightness: Bool?, writable: Bool,
         state: [String: Any], ambient: Any?) {
        self.brightness = brightness
        self.linearBrightness = linearBrightness
        self.autoBrightness = autoBrightness
        self.canSetAutoBrightness = autoBrightness != nil && writable
        nits = Self.number(state["NitsPhysical"])
        ambientLux = Self.number(state["AggregatedLux"]) ?? Self.number(ambient)
        edrHeadroom = Self.number(state["EDRHeadroom"]).flatMap { $0 >= 1 ? $0 : nil }
    }

    private static func number(_ value: Any?) -> Double? {
        guard let value = value as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID(),
              value.doubleValue.isFinite, value.doubleValue >= 0 else { return nil }
        return value.doubleValue
    }
}

// --- 无读数不允许写入。返回成功后再向系统确认开关状态。 ---
struct AppleAutoBrightness {
    let read: () -> Bool?
    let write: ((Bool) -> Int32)?

    static func decode(status: Int32, byte: UInt8) -> Bool? {
        guard status == 0, byte <= 1 else { return nil }
        return byte == 1
    }

    func set(_ enabled: Bool) throws {
        guard let write, let old = read() else { throw HardwareError.unsupported }
        guard old != enabled else { return }
        guard write(enabled) == 0, read() == enabled else { throw HardwareError.writeFailed }
    }
}

enum AppleBacklight {
    private typealias CanChange = @convention(c) (CGDirectDisplayID) -> Bool
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias HasAmbient = @convention(c) (CGDirectDisplayID) -> Int32
    private typealias GetAmbient = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<UInt8>) -> Int32
    private typealias SetAmbient = @convention(c) (CGDirectDisplayID, Bool) -> Int32

    private static let library = dlopen(
        "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY
    )
    private static let canChange: CanChange? = symbol("DisplayServicesCanChangeBrightness")
    private static let getLevel: Get? = symbol("DisplayServicesGetBrightness")
    private static let getLinear: Get? = symbol("DisplayServicesGetLinearBrightness")
    private static let setLevel: Set? = symbol("DisplayServicesSetBrightness")
    private static let hasAmbient: HasAmbient? = symbol("DisplayServicesHasAmbientLightCompensation")
    private static let getAmbient: GetAmbient? = symbol("DisplayServicesAmbientLightCompensationEnabled")
    private static let setAmbient: SetAmbient? = symbol("DisplayServicesEnableAmbientLightCompensation")

    private static func symbol<T>(_ key: String) -> T? {
        guard let library, let pointer = dlsym(library, key) else { return nil }
        return unsafeBitCast(pointer, to: T.self)
    }

    static func accepts(_ id: CGDirectDisplayID) -> Bool {
        CGDisplayIsBuiltin(id) == 1 || CGDisplayVendorNumber(id) == 0x0610
    }

    private static func level(_ id: CGDirectDisplayID, using get: Get?) -> Double? {
        guard let get else { return nil }
        var value = Float.nan
        guard get(id, &value) == 0, (0...1).contains(value) else { return nil }
        return Double(value)
    }

    static func read(_ id: CGDirectDisplayID) -> Double? {
        guard accepts(id), canChange?(id) == true, setLevel != nil else { return nil }
        return level(id, using: getLevel)
    }

    static func set(_ value: Double, for id: CGDirectDisplayID) throws {
        guard setLevel?(id, Float(value)) == 0 else { throw HardwareError.writeFailed }
    }

    static func automatic(_ id: CGDirectDisplayID) -> AppleAutoBrightness {
        let read: () -> Bool? = {
            guard accepts(id), hasAmbient?(id) == 1, let getAmbient else { return nil }
            var byte = UInt8.max
            let result = getAmbient(id, &byte)
            return AppleAutoBrightness.decode(status: result, byte: byte)
        }
        return AppleAutoBrightness(read: read, write: setAmbient.map { set in { set(id, $0) } })
    }

    static func report(_ id: CGDirectDisplayID) throws -> AppleBrightnessReport {
        guard accepts(id) else { throw HardwareError.unsupported }
        let automatic = automatic(id)
        let client = BrightnessProperties()
        let state = client?.copy("CBDisplayBrightnessState", display: id) as? [String: Any] ?? [:]
        var ambient = client?.copy("AggregatedLux", display: id)
        if ambient == nil, CGDisplayIsBuiltin(id) == 1 { ambient = client?.copy("AggregatedLux") }
        return AppleBrightnessReport(brightness: level(id, using: getLevel),
                                     linearBrightness: level(id, using: getLinear),
                                     autoBrightness: automatic.read(), writable: automatic.write != nil,
                                     state: state, ambient: ambient)
    }
}

// --- 每台设备独立查询。全局环境光仅供内建屏使用，禁止套用到外接屏。 ---
private struct BrightnessProperties {
    private typealias DisplayCopy = @convention(c) (AnyObject, Selector, NSString, UInt64) -> Unmanaged<AnyObject>?
    private typealias GlobalCopy = @convention(c) (AnyObject, Selector, NSString) -> Unmanaged<AnyObject>?
    private static let library = dlopen(
        "/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY
    )
    private let client: NSObject

    init?() {
        guard Self.library != nil, let type = NSClassFromString("DisplayServicesClient") as? NSObject.Type else {
            return nil
        }
        client = type.init()
    }

    func copy(_ key: String, display: CGDirectDisplayID? = nil) -> AnyObject? {
        let selector = NSSelectorFromString(display == nil ? "copyPropertyForKey:" : "copyPropertyForKey:andDisplay:")
        guard let method = class_getInstanceMethod(type(of: client), selector),
              let encoding = method_getTypeEncoding(method),
              String(cString: encoding) == (display == nil ? "@24@0:8@16" : "@32@0:8@16Q24") else { return nil }
        let implementation = method_getImplementation(method)
        if let display {
            let read = unsafeBitCast(implementation, to: DisplayCopy.self)
            return read(client, selector, key as NSString, UInt64(display))?.takeRetainedValue()
        }
        let read = unsafeBitCast(implementation, to: GlobalCopy.self)
        return read(client, selector, key as NSString)?.takeRetainedValue()
    }
}
