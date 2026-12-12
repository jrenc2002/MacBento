/**
 * [INPUT]: DisplayHardware 提供实际背光与半档误差。CombinedBrightness 换算两段亮度，界面提供当前屏幕身份。
 * [OUTPUT]: BacklightSample 还原组合位置并核验硬件写入。BrightnessOptions 按 UUID 区分已保存范围与首次使用的默认值，背光确认后再调软件亮度。
 * [POS]: 单屏组合亮度和系统快捷指令复用硬件读回。设备切换或读数不符时中止后续操作。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct BacklightSample: Equatable {
    let level: Double
    var tolerance = 0.005

    func position(on mapping: CombinedBrightness, software: Double) -> Double? {
        mapping.position(hardware: level, software: software, tolerance: tolerance)
    }

    func matches(_ requested: Double) -> Bool {
        (0...1).contains(level) && (0...0.5).contains(tolerance)
            && abs(requested - level) <= tolerance + Double.ulpOfOne
    }

    // MARK: - 已在半档误差内则跳过写入。部分面板要等一次刷新才报告新值。
    @MainActor
    static func setVerified(_ level: Double, isCurrent: () -> Bool, read: () async throws -> Self,
                            write: (Double) async throws -> Void) async throws -> Self {
        guard (0...1).contains(level) else { throw HardwareError.range }
        try Task.checkCancellation()
        guard isCurrent() else { throw HardwareError.noDevice }
        var sample = try await read()
        try Task.checkCancellation()
        guard isCurrent() else { throw HardwareError.noDevice }
        if !sample.matches(level) {
            try await write(level)
            guard isCurrent() else { throw HardwareError.noDevice }
            sample = try await read()
            if !sample.matches(level) {
                try await Task.sleep(for: .milliseconds(150))
                guard isCurrent() else { throw HardwareError.noDevice }
                sample = try await read()
            }
            guard sample.matches(level) else { throw HardwareError.writeFailed }
        }
        try Task.checkCancellation()
        guard isCurrent() else { throw HardwareError.noDevice }
        return sample
    }
}

struct BrightnessOptions: Codable, Equatable {
    var enabled = false
    var mapping: CombinedBrightness

    private static func key(_ uuid: String) -> String { "combinedBrightness." + uuid }

    static func saved(_ uuid: String, from defaults: UserDefaults = .standard) -> Self? {
        guard let data = defaults.data(forKey: key(uuid)),
              let value = try? JSONDecoder().decode(Self.self, from: data), value.mapping.isValid else { return nil }
        return value
    }

    static func load(_ uuid: String, apple: Bool, from defaults: UserDefaults = .standard) -> Self {
        if let value = saved(uuid, from: defaults) { return value }
        var mapping = CombinedBrightness(apple: apple)
        // 首次使用保留一成硬件亮度。若面板会在零背光时熄灭，软件层仍能继续调暗。
        mapping.minimum = 0.1
        return Self(mapping: mapping)
    }

    func save(_ uuid: String, to defaults: UserDefaults = .standard) {
        guard mapping.isValid, let encoded = try? JSONEncoder().encode(self) else { return }
        defaults.set(encoded, forKey: Self.key(uuid))
    }

    // MARK: - 软件分量仅在硬件已到位后提交。
    @MainActor
    func apply(_ position: Double, isCurrent: () -> Bool, read: () async throws -> BacklightSample,
               write: (Double) async throws -> Void, dim: (Double) throws -> Void) async throws {
        guard enabled, let levels = mapping.levels(at: position) else { throw HardwareError.range }
        _ = try await BacklightSample.setVerified(levels.hardware, isCurrent: isCurrent, read: read, write: write)
        try dim(levels.software)
    }
}
