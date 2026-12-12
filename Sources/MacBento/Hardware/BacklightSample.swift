/**
 * [INPUT]: DisplayHardware 提供实际背光与半档误差。CombinedBrightness 换算两段亮度，界面提供当前屏幕身份。
 * [OUTPUT]: BacklightSample 还原组合位置。BrightnessOptions 按 UUID 存储开关和范围。apply 核实背光后再调软件亮度。
 * [POS]: 单屏组合读写的顺序边界。没有定时器。设备切换、读数不符或软件亮度已被修改时不覆盖新状态。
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
}

struct BrightnessOptions: Codable, Equatable {
    var enabled = false
    var mapping: CombinedBrightness

    private static func key(_ uuid: String) -> String { "combinedBrightness." + uuid }

    static func load(_ uuid: String, apple: Bool, from defaults: UserDefaults = .standard) -> Self {
        if let data = defaults.data(forKey: key(uuid)),
           let saved = try? JSONDecoder().decode(Self.self, from: data), saved.mapping.isValid {
            return saved
        }
        var mapping = CombinedBrightness(apple: apple)
        // 首次使用保留一成硬件亮度。若面板会在零背光时熄灭，软件层仍能继续调暗。
        mapping.minimum = 0.1
        return Self(mapping: mapping)
    }

    func save(_ uuid: String, to defaults: UserDefaults = .standard) {
        guard mapping.isValid, let encoded = try? JSONEncoder().encode(self) else { return }
        defaults.set(encoded, forKey: Self.key(uuid))
    }

    // MARK: - 低段不重复写入已到下限的背光。部分显示器要等一次刷新才报告新值。
    @MainActor
    func apply(_ position: Double, isCurrent: () -> Bool, read: () async throws -> BacklightSample,
               write: (Double) async throws -> Void, dim: (Double) throws -> Void) async throws {
        guard enabled, let levels = mapping.levels(at: position) else { throw HardwareError.range }
        guard isCurrent() else { throw HardwareError.noDevice }
        var sample = try await read()
        try Task.checkCancellation()
        guard isCurrent() else { throw HardwareError.noDevice }
        if !sample.matches(levels.hardware) {
            try await write(levels.hardware)
            guard isCurrent() else { throw HardwareError.noDevice }
            sample = try await read()
            if !sample.matches(levels.hardware) {
                try await Task.sleep(for: .milliseconds(150))
                guard isCurrent() else { throw HardwareError.noDevice }
                sample = try await read()
            }
            guard sample.matches(levels.hardware) else { throw HardwareError.writeFailed }
        }
        try Task.checkCancellation()
        guard isCurrent() else { throw HardwareError.noDevice }
        try dim(levels.software)
    }
}
