/**
 * [INPUT]: CoreGraphics 提供每块屏幕的三通道校色曲线。
 * [OUTPUT]: ToneSettings 向色彩预设和滑块提供同一范围。ToneAdjustment 区分保留参数与生效参数，ToneCurve 叠加全局与分通道调节。readTable 仅供 XDR 与标准校验读取原始值。
 * [POS]: Color 的曲线运算层。按原始采样先算伽马和明暗区域，再应用对比度与通道增益。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics
import Foundation

struct ToneAdjustment: Equatable {
    var settings = ToneSettings()
    var suspended = false
    var effective: ToneSettings { suspended ? ToneSettings() : settings }
}

struct ToneSettings: Equatable, Codable {
    static let offsetRange = -1.0...1.0
    static let contrastRange = 0.6...1.6
    static let gammaRange = 0.5...2.0
    static let gainRange = 0.5...1.5

    struct Channel: Equatable, Codable {
        var gamma = 1.0
        var highlights = 0.0
        var shadows = 0.0
    }

    var temperature = 0.0
    var contrast = 1.0
    var gamma = 1.0
    var red = 1.0
    var green = 1.0
    var blue = 1.0
    var highlights = 0.0
    var shadows = 0.0
    var redCurve = Channel()
    var greenCurve = Channel()
    var blueCurve = Channel()

    var isValid: Bool {
        let overall = Channel(gamma: gamma, highlights: highlights, shadows: shadows)
        return Self.offsetRange.contains(temperature) && Self.contrastRange.contains(contrast)
            && [red, green, blue].allSatisfy(Self.gainRange.contains)
            && [overall, redCurve, greenCurve, blueCurve].allSatisfy {
                Self.gammaRange.contains($0.gamma) && Self.offsetRange.contains($0.highlights)
                    && Self.offsetRange.contains($0.shadows)
            }
    }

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
        guard let curve = readTable(id), curve.isUsable else { return nil }
        return curve
    }

    static func readTable(_ id: CGDirectDisplayID) -> ToneCurve? {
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
        return curve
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
        func channel(_ values: [Float], _ curve: ToneSettings.Channel, gain: Double) -> [Float] {
            let exponent = 1 / (settings.gamma * curve.gamma)
            let highlights = min(1, max(-1, settings.highlights + curve.highlights))
            let shadows = min(1, max(-1, settings.shadows + curve.shadows))
            return values.map { sample in
                var tone = pow(Double(sample), exponent)
                let strength = tone < 0.5 ? shadows : highlights
                if strength != 0 {
                    // 两段三次曲线在中灰处平滑相接。强度限制在 ±1，保留黑白端点且不反转明暗。
                    let distance = 2 * tone - 1
                    tone += strength * min(tone, 1 - tone) * distance * distance
                }
                let value = ((tone - 0.5) * settings.contrast + 0.5) * gain
                return Float(min(1, max(0, value)))
            }
        }
        let gains = settings.gains
        return ToneCurve(
            red: channel(red, settings.redCurve, gain: gains.red),
            green: channel(green, settings.greenCurve, gain: gains.green),
            blue: channel(blue, settings.blueCurve, gain: gains.blue)
        )
    }
}
