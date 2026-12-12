/**
 * [INPUT]: CoreGraphics 提供每块屏幕的三通道校色曲线。
 * [OUTPUT]: ToneAdjustment 区分保留参数与生效参数，ToneCurve 读取、合成和写回曲线。
 * [POS]: Color 模块的曲线运算层，每次从原始曲线开始，避免重复调节累积误差。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics
import Foundation

struct ToneAdjustment: Equatable {
    var settings = ToneSettings()
    var suspended = false
    var effective: ToneSettings { suspended ? ToneSettings() : settings }
}

struct ToneSettings: Equatable {
    var temperature = 0.0
    var contrast = 1.0
    var gamma = 1.0
    var red = 1.0
    var green = 1.0
    var blue = 1.0

    // 相对色温以原始白点为零。只衰减反向通道，避免亮部溢出。
    var gains: (red: Double, green: Double, blue: Double) {
        let warm = max(0, temperature)
        let cool = max(0, -temperature)
        return (red * (1 - 0.32 * cool), green * (1 - 0.12 * abs(temperature)), blue * (1 - 0.52 * warm))
    }
}

struct ToneCurve: Equatable {
    let red: [Float]
    let green: [Float]
    let blue: [Float]

    static func read(_ id: CGDirectDisplayID) -> ToneCurve? {
        let capacity = CGDisplayGammaTableCapacity(id)
        guard capacity > 1 else { return nil }
        var count: UInt32 = 0
        var red = [Float](repeating: 0, count: Int(capacity))
        var green = red
        var blue = red
        guard CGGetDisplayTransferByTable(id, capacity, &red, &green, &blue, &count) == .success,
              count > 1, count <= capacity else { return nil }
        let curve = ToneCurve(
            red: Array(red.prefix(Int(count))),
            green: Array(green.prefix(Int(count))),
            blue: Array(blue.prefix(Int(count)))
        )
        return curve.isUsable ? curve : nil
    }

    // 部分显示器报告读取成功，却只返回零。禁止将这种曲线作为还原点。
    var isUsable: Bool {
        red.count > 1 && red.count == green.count && red.count == blue.count &&
            [red, green, blue].allSatisfy { samples in
                samples.allSatisfy { (0...1).contains($0) } && (samples.last ?? 0) > 0
            }
    }

    func write(_ id: CGDirectDisplayID) -> Bool {
        guard isUsable else { return false }
        return CGSetDisplayTransferByTable(id, UInt32(red.count), red, green, blue) == .success
    }

    func applying(_ settings: ToneSettings) -> ToneCurve {
        guard settings != ToneSettings() else { return self }
        func channel(_ values: [Float], gain: Double) -> [Float] {
            values.map { sample in
                let midtones = pow(Double(sample), 1 / settings.gamma)
                let value = ((midtones - 0.5) * settings.contrast + 0.5) * gain
                return Float(min(1, max(0, value)))
            }
        }
        let gains = settings.gains
        return ToneCurve(
            red: channel(red, gain: gains.red),
            green: channel(green, gain: gains.green),
            blue: channel(blue, gain: gains.blue)
        )
    }
}
