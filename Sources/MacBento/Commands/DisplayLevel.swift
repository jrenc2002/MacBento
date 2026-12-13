/**
 * [INPUT]: 接收命令行 min、max、value 和 offset，以及硬件通道的归一化读数。
 * [OUTPUT]: DisplayLevel 转换脚本量程和设备比例，向文本与 JSON 输出提供同一套有效边界与选值规则。
 * [POS]: 单屏连续控制共用此规则。角度只允许使用偏移标记，不能改量程。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct DisplayLevel: Equatable {
    private enum Limit: Equatable {
        case omitted, requested, number(Double)
        var bound: Double? {
            if case let .number(value) = self { return value }
            return nil
        }
    }

    private var lower = Limit.omitted
    private var upper = Limit.omitted
    private var includeValue = false
    private(set) var offset = false

    var minimum: Double { lower.bound ?? 0 }
    var maximum: Double { upper.bound ?? 1 }
    var showsValue: Bool { includeValue || (lower != .requested && upper != .requested) }
    private var span: Double { maximum - minimum }
    var valid: Bool { span.isFinite && span > 0 }
    var allowsAngle: Bool { lower == .omitted && upper == .omitted && !includeValue }
    var isDefault: Bool { self == Self() }

    mutating func accept(_ key: String, value: String?, writing: Bool) -> Bool {
        switch key {
        case "min", "max":
            let limit: Limit
            if let value {
                guard let number = Double(value), number.isFinite else { return false }
                limit = .number(number)
            } else {
                guard !writing else { return false }
                limit = .requested
            }
            if key == "min", lower == .omitted { lower = limit }
            else if key == "max", upper == .omitted { upper = limit }
            else { return false }
        case "offset" where writing && !offset && value == nil: offset = true
        case "value" where !writing && !includeValue && value == nil: includeValue = true
        default: return false
        }
        return true
    }

    // MARK: - 绝对值减去量程起点。偏移量只除以跨度。
    func normalized(_ text: String) -> Double? {
        let percent = text.hasSuffix("%")
        guard valid, let number = Double(percent ? String(text.dropLast()) : text), number.isFinite else {
            return nil
        }
        let ratio = percent ? number / 100 : (number - (offset ? 0 : minimum)) / span
        let range = offset ? -1.0...1.0 : 0.0...1.0
        return range.contains(ratio) ? ratio : nil
    }

    func output(fraction: Double) -> String {
        let value = minimum + fraction * span
        var result = [Double]()
        if showsValue { result.append(value) }
        if lower == .requested { result.append(minimum) }
        if upper == .requested { result.append(maximum) }
        return result.map { String(format: "%.15g", $0) }.joined(separator: ",")
    }

    // MARK: - Apple 背光不经 DDC。其余连续控制按显示器声明的最大值换算。
    static func current(_ feature: DDCFeature, for id: UInt32) async throws -> Double {
        if feature == .brightness { return try await DisplayHardware.brightness(for: id) }
        let reading = try await DisplayHardware.readVCP(feature.rawValue, for: id)
        guard let fraction = reading.fraction else { throw HardwareError.unsupported }
        return fraction
    }

    static func applying(_ delta: Double, to fraction: Double) -> Double {
        min(1, max(0, fraction + delta))
    }
}
