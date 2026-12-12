/**
 * [INPUT]: DisplayCatalog 核实在线状态。依赖 DisplayServices、MonitorConnection 和设备实际返回的量程。
 * [OUTPUT]: 提供 DisplayHardware 异步亮度接口、EDID、硬件快照、按需控制查询和单项写入。
 * [POS]: Hardware 的统一入口。串行执行总线操作，避免界面和快捷键交错收发。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics
import Foundation

struct HardwareSnapshot {
    var appleBrightness: Double?
    var controls: [DDCFeature: DDCReading] = [:]

    var brightness: Double? {
        appleBrightness ?? controls[.brightness]?.fraction
    }
}

enum DisplayHardware {
    private static let queue = DispatchQueue(label: "OpenBetterDisplay.hardware", qos: .userInitiated)

    private static func perform<T>(_ operation: @escaping () throws -> T) async throws -> T {
        try Task.checkCancellation()
        return try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result(catching: operation)) }
        }
    }

    static func edid(for id: CGDirectDisplayID) async throws -> Data {
        try await perform { try MonitorConnection(display: id).edid }
    }

    static func readVCP(_ code: UInt8, for id: CGDirectDisplayID) async throws -> DDCReading {
        try await perform { try MonitorConnection(display: id).readVCP(code) }
    }

    static func capabilities(for id: CGDirectDisplayID) async throws -> DDCCapabilities {
        let monitor = try await perform { try MonitorConnection(display: id) }
        // 每个分段单独排队，允许快捷键在长报文之间执行。
        return try await DDCCapabilities.fetch { offset in
            try await perform { try monitor.capabilityFragment(offset: offset) }
        }
    }

    static func colorLevels(for id: CGDirectDisplayID) async throws -> [DDCFeature: DDCReading] {
        try await perform {
            let monitor = try MonitorConnection(display: id)
            var values: [DDCFeature: DDCReading] = [:]
            for feature in DDCFeature.gains + DDCFeature.blackLevels {
                values[feature] = try? monitor.read(feature)
            }
            return values
        }
    }

    static func brightness(for id: CGDirectDisplayID) async throws -> Double {
        try await perform {
            guard DisplayCatalog.isOnline(id) else { throw HardwareError.noDevice }
            if let value = AppleBacklight.read(id) { return value }
            guard CGDisplayIsBuiltin(id) == 0 else { throw HardwareError.unavailable }
            let reading = try MonitorConnection(display: id).read(.brightness)
            guard let value = reading.fraction else { throw HardwareError.unsupported }
            return value
        }
    }

    static func setBrightness(_ value: Double, for id: CGDirectDisplayID) async throws {
        try await setLevel(value, feature: .brightness, for: id)
    }

    static func setLevel(_ value: Double, feature: DDCFeature, for id: CGDirectDisplayID) async throws {
        guard (0...1).contains(value), feature.isContinuous else {
            throw HardwareError.range
        }
        try await perform {
            guard DisplayCatalog.isOnline(id) else { throw HardwareError.noDevice }
            if feature == .brightness, AppleBacklight.read(id) != nil {
                try AppleBacklight.set(value, for: id)
                return
            }
            guard CGDisplayIsBuiltin(id) == 0 else { throw HardwareError.unavailable }
            let monitor = try MonitorConnection(display: id)
            let raw = try monitor.read(feature).scaled(to: value)
            try monitor.write(raw, to: feature)
        }
    }

    static func setMuted(_ muted: Bool, for id: CGDirectDisplayID) async throws {
        try await setDiscrete(muted ? 1 : 2, feature: .mute, for: id)
    }

    static func selectInput(_ input: UInt16, for id: CGDirectDisplayID) async throws {
        guard (1...255).contains(input) else { throw HardwareError.range }
        try await setDiscrete(input, feature: .input, for: id)
    }

    private static func setDiscrete(_ value: UInt16, feature: DDCFeature, for id: CGDirectDisplayID) async throws {
        try await perform {
            let monitor = try MonitorConnection(display: id)
            let reading = try monitor.read(feature)
            if reading.current != value { try monitor.write(value, to: feature) }
        }
    }

    static func snapshot(for id: CGDirectDisplayID) async throws -> HardwareSnapshot {
        try await perform {
            guard DisplayCatalog.isOnline(id) else { throw HardwareError.noDevice }
            var result = HardwareSnapshot(appleBrightness: AppleBacklight.read(id))
            if CGDisplayIsBuiltin(id) != 0 {
                guard result.appleBrightness != nil else { throw HardwareError.unavailable }
                return result
            }
            let monitor: MonitorConnection
            do { monitor = try MonitorConnection(display: id) }
            catch {
                guard result.appleBrightness != nil else { throw error }
                return result
            }
            for feature in DDCFeature.standard {
                if feature == .brightness, result.appleBrightness != nil { continue }
                result.controls[feature] = try? monitor.read(feature)
            }
            guard result.brightness != nil || !result.controls.isEmpty else { throw HardwareError.noReply }
            return result
        }
    }
}

// --- 内建屏和苹果外接屏。先核实背光能力，避免将系统占位值当作实测亮度。 ---
private enum AppleBacklight {
    private typealias CanChange = @convention(c) (CGDirectDisplayID) -> Bool
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private static let library = dlopen(
        "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY
    )

    static func read(_ id: CGDirectDisplayID) -> Double? {
        guard CGDisplayIsBuiltin(id) == 1 || CGDisplayVendorNumber(id) == 0x0610,
              let library, let supported = dlsym(library, "DisplayServicesCanChangeBrightness"),
              let get = dlsym(library, "DisplayServicesGetBrightness"),
              dlsym(library, "DisplayServicesSetBrightness") != nil,
              unsafeBitCast(supported, to: CanChange.self)(id) else { return nil }
        var value = Float.nan
        guard unsafeBitCast(get, to: Get.self)(id, &value) == 0, (0...1).contains(value) else { return nil }
        return Double(value)
    }

    static func set(_ value: Double, for id: CGDirectDisplayID) throws {
        guard let library, let set = dlsym(library, "DisplayServicesSetBrightness"),
              unsafeBitCast(set, to: Set.self)(id, Float(value)) == 0 else { throw HardwareError.writeFailed }
    }
}
