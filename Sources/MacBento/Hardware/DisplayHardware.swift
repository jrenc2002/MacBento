/**
 * [INPUT]: DisplayCatalog 核实在线状态。依赖 AppleBacklight、BacklightSample、MonitorConnection、CECDevice 和设备实际返回的量程。
 * [OUTPUT]: 提供背光、自动亮度、Apple 亮度报告、EDID 和快照。CEC 按需发送，整机睡眠时限时等待待机指令。LevelAdjustment 在同一队列内按原量程同步变化量。输入源、外屏音量、静音与对比度写入前复核身份。
 * [POS]: Hardware 的统一入口。串行执行总线操作，避免界面和快捷键交错收发。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics
import Foundation
import os

struct HardwareSnapshot {
    var appleBrightness: Double?
    var controls: [DDCFeature: DDCReading] = [:]

    var brightness: Double? {
        appleBrightness ?? controls[.brightness]?.fraction
    }
}

// MARK: - 变化量在同一轮硬件队列内读、写、核对。同值同步保留原来的单次读写。
enum LevelAdjustment: Equatable {
    case absolute(Double)
    case measure(Double)
    case offset(Double)

    func target(from before: Double) throws -> Double {
        guard (0...1).contains(before) else { throw HardwareError.unsupported }
        switch self {
        case let .absolute(value), let .measure(value):
            guard (0...1).contains(value) else { throw HardwareError.range }
            return value
        case let .offset(delta):
            guard (-1...1).contains(delta) else { throw HardwareError.range }
            return min(1, max(0, before + delta))
        }
    }

    // 队列已核对身份。绝对写入沿用原读写次数，变化量在写入前及读回时再核对身份。
    func apply(current: () -> Bool, read: () throws -> DDCReading,
               write: (UInt16) throws -> Void) throws -> Double {
        let before = try read()
        guard let level = before.fraction else { throw HardwareError.unsupported }
        let next = try before.scaled(to: target(from: level))
        if case .absolute = self { try write(next); return 0 }
        guard current() else { throw HardwareError.noDevice }
        guard next != before.current else { return 0 }
        try write(next)
        guard current() else { throw HardwareError.noDevice }
        let after = try read()
        guard current() else { throw HardwareError.noDevice }
        guard after.maximum == before.maximum, after.current == next, let value = after.fraction else {
            throw HardwareError.writeFailed
        }
        return value - level
    }

    func applyApple(_ before: Double, current: () -> Bool, read: () -> Double?,
                    write: (Double) throws -> Void) throws -> Double {
        let next = try target(from: before)
        if case .absolute = self { try write(next); return 0 }
        guard current() else { throw HardwareError.noDevice }
        guard next != before else { return 0 }
        try write(next)
        guard current() else { throw HardwareError.noDevice }
        guard let after = read(), BacklightSample(level: after).matches(next) else {
            throw HardwareError.writeFailed
        }
        guard current() else { throw HardwareError.noDevice }
        return after - before
    }
}

enum DisplayHardware {
    private static let queue = DispatchQueue(label: "MacBento.hardware", qos: .userInitiated)

    private static func perform<T>(_ operation: @escaping () throws -> T) async throws -> T {
        try Task.checkCancellation()
        return try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result(catching: operation)) }
        }
    }

    static func edid(for id: CGDirectDisplayID) async throws -> Data {
        try await perform { try MonitorConnection(display: id).edid }
    }

    @MainActor static func cecConnection(for id: CGDirectDisplayID, expectedUUID: String) async throws -> CECConnection {
        try CECDevice.checkDisplay(id, uuid: expectedUUID)
        return try await perform { try CECDevice.detect(id, uuid: expectedUUID) }
    }

    @MainActor static func sendCEC(_ command: CECCommand, to connection: CECConnection) async throws {
        try CECDevice.checkDisplay(connection.displayID, uuid: connection.uuid)
        guard case .power = command else {
            return try await perform { try CECDevice.send(command, to: connection) }
        }
        // 硬件队列不继承 Task 取消标志。取消在排队或检测中的电源请求。
        let cancelled = OSAllocatedUnfairLock(initialState: false)
        try await withTaskCancellationHandler {
            try await perform {
                try CECDevice.send(command, to: connection) {
                    if cancelled.withLock({ $0 }) { throw CancellationError() }
                }
            }
        } onCancel: { cancelled.withLock { $0 = true } }
    }

    // MARK: - willSleep 回调返回后系统即可挂起。最多等一秒，防止排队的待机指令延至唤醒后。
    @MainActor static func standbyBeforeSleep(_ id: CGDirectDisplayID, target: CECPowerTarget) throws {
        try CECDevice.checkDisplay(id, uuid: target.uuid)
        let deadline = ContinuousClock.now.advanced(by: .seconds(1))
        let result = OSAllocatedUnfairLock<Result<Void, Error>?>(initialState: nil)
        let done = DispatchSemaphore(value: 0)
        queue.async {
            let outcome = Result<Void, Error> {
                guard ContinuousClock.now < deadline else { throw CECError.expired }
                let link = try CECDevice.detect(id, uuid: target.uuid)
                try target.verify(link, displayID: id)
                try CECDevice.send(.power(.standby), to: link) {
                    guard ContinuousClock.now < deadline else { throw CECError.expired }
                }
            }
            result.withLock { $0 = outcome }
            done.signal()
        }
        guard done.wait(timeout: .now() + 1) == .success,
              let outcome = result.withLock({ $0 }) else { throw CECError.timeout }
        try outcome.get()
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

    static func appleBrightnessReport(for id: CGDirectDisplayID) async throws -> AppleBrightnessReport {
        try await perform {
            guard DisplayCatalog.isOnline(id) else { throw HardwareError.noDevice }
            return try AppleBacklight.report(id)
        }
    }

    static func setAutoBrightness(_ enabled: Bool, for id: CGDirectDisplayID) async throws {
        try await perform {
            guard DisplayCatalog.isOnline(id) else { throw HardwareError.noDevice }
            try AppleBacklight.automatic(id).set(enabled)
        }
    }

    static func brightness(for id: CGDirectDisplayID) async throws -> Double {
        try await backlight(for: id).level
    }

    static func backlight(for id: CGDirectDisplayID) async throws -> BacklightSample {
        try await perform {
            guard DisplayCatalog.isOnline(id) else { throw HardwareError.noDevice }
            if let value = AppleBacklight.read(id) { return BacklightSample(level: value) }
            guard CGDisplayIsBuiltin(id) == 0 else { throw HardwareError.unavailable }
            let reading = try MonitorConnection(display: id).read(.brightness)
            guard let value = reading.fraction else { throw HardwareError.unsupported }
            return BacklightSample(level: value, tolerance: 0.5 / Double(reading.maximum))
        }
    }

    static func setBrightness(_ value: Double, for id: CGDirectDisplayID) async throws {
        try await setLevel(value, feature: .brightness, for: id)
    }

    static func setLevel(_ value: Double, feature: DDCFeature, for id: CGDirectDisplayID,
                         expectedUUID: String? = nil) async throws {
        guard (0...1).contains(value), feature.isContinuous else {
            throw HardwareError.range
        }
        _ = try await adjustLevel(.absolute(value), feature: feature, for: id, expectedUUID: expectedUUID)
    }

    static func adjustLevel(_ adjustment: LevelAdjustment, feature: DDCFeature, for id: CGDirectDisplayID,
                            expectedUUID: String?) async throws -> Double {
        guard feature.isContinuous else { throw HardwareError.unsupported }
        return try await perform {
            func current() -> Bool {
                DisplayCatalog.isOnline(id) && (expectedUUID == nil || DisplayCatalog.identity(id) == expectedUUID)
            }
            guard current() else { throw HardwareError.noDevice }
            if feature == .brightness, let before = AppleBacklight.read(id) {
                return try adjustment.applyApple(before, current: current, read: {
                    AppleBacklight.read(id)
                }, write: { try AppleBacklight.set($0, for: id) })
            }
            guard CGDisplayIsBuiltin(id) == 0 else { throw HardwareError.unavailable }
            let monitor = try MonitorConnection(display: id)
            return try adjustment.apply(current: current, read: {
                try monitor.read(feature)
            }, write: { try monitor.write($0, to: feature) })
        }
    }

    @MainActor static func adjustAudio(_ command: MonitorAudio, on screen: DisplayInfo) async throws -> DDCReading {
        try await monitor(.audio(command), on: screen)
    }

    @MainActor static func monitor(_ command: MonitorCommand, on screen: DisplayInfo) async throws -> DDCReading {
        let id = screen.id
        guard !screen.builtIn, AdvancedDisplayAPI.isVirtual(id) == false else { throw HardwareError.unavailable }
        let cancelled = OSAllocatedUnfairLock(initialState: false)
        return try await withTaskCancellationHandler {
            try await perform {
                func current() -> Bool {
                    guard DisplayCatalog.isOnline(id), CGDisplayIsBuiltin(id) == 0, CGDisplayIsActive(id) == 1,
                          CGDisplayIsAsleep(id) == 0, DisplayCatalog.identity(id) == screen.uuid else { return false }
                    if case .audio = command { return true }
                    return CGDisplayIsInMirrorSet(id) == 0
                }
                guard current() else { throw HardwareError.noDevice }
                if cancelled.withLock({ $0 }) { throw CancellationError() }
                let monitor = try MonitorConnection(display: id)
                return try command.apply(current: current, read: {
                    try monitor.read(command.feature)
                }, write: { value in
                    if cancelled.withLock({ $0 }) { throw CancellationError() }
                    try monitor.write(value, to: command.feature)
                })
            }
        } onCancel: { cancelled.withLock { $0 = true } }
    }

    static func setMuted(_ muted: Bool, for id: CGDirectDisplayID) async throws {
        try await setDiscrete(muted ? 1 : 2, feature: .mute, for: id)
    }

    static func selectInput(_ input: UInt16, for id: CGDirectDisplayID, expectedUUID: String? = nil) async throws {
        guard (1...255).contains(input) else { throw HardwareError.range }
        guard let uuid = expectedUUID ?? DisplayCatalog.identity(id) else { throw HardwareError.noDevice }
        try await setDiscrete(input, feature: .input, for: id, expectedUUID: uuid)
    }

    private static func setDiscrete(_ value: UInt16, feature: DDCFeature, for id: CGDirectDisplayID,
                                    expectedUUID: String? = nil) async throws {
        try await perform {
            func checkIdentity() throws {
                if let expectedUUID, !DisplayCatalog.isOnline(id) || DisplayCatalog.identity(id) != expectedUUID {
                    throw HardwareError.noDevice
                }
            }
            try checkIdentity()
            let monitor = try MonitorConnection(display: id)
            let reading = try monitor.read(feature)
            try checkIdentity()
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
