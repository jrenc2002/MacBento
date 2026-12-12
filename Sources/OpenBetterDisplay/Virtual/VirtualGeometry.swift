/**
 * [INPUT]: 读取首选模式、HiDPI、尺寸单位和整数百分比范围。
 * [OUTPUT]: VirtualSize 按首选模式换算物理尺寸，VirtualScaleRange 提供有界的同比例档位。
 * [POS]: 编辑预览与系统连接使用同一份结果。物理尺寸不随附加模式变化。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

enum VirtualSize: Codable, Equatable {
    case automatic
    case inches(Double)
    case pixelsPerInch(Double)

    struct Resolved {
        let millimeters: CGSize
        let inches: Double
        let pixelsPerInch: Double

        var summary: String {
            let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...2))
            return "\(inches.formatted(format)) 英寸 · \(pixelsPerInch.formatted(format)) PPI"
        }
    }

    func resolve(primary: VirtualMode, hiDPI: Bool) -> Resolved? {
        guard primary.width > 0, primary.height > 0 else { return nil }
        let width = Double(primary.width)
        let height = Double(primary.height)
        let diagonal = hypot(width, height)
        let scale: Double = hiDPI ? 2 : 1
        let pointsPerInch: Double
        switch self {
        case .automatic: pointsPerInch = 110 // 沿用旧版默认的逻辑点密度。
        case .inches(let inches): pointsPerInch = diagonal / inches
        case .pixelsPerInch(let ppi): pointsPerInch = ppi / scale
        }
        guard pointsPerInch.isFinite, pointsPerInch > 0 else { return nil }
        let millimeters = CGSize(width: width * 25.4 / pointsPerInch, height: height * 25.4 / pointsPerInch)
        let bounds: ClosedRange<CGFloat> = 1...CGFloat(UInt16.max)
        guard bounds.contains(millimeters.width), bounds.contains(millimeters.height) else { return nil }
        return Resolved(millimeters: millimeters, inches: diagonal / pointsPerInch,
                        pixelsPerInch: pointsPerInch * scale)
    }
}

// MARK: - 在迭代前计算数量。升序输入，按分辨率从大到小预览和提交。

struct VirtualScaleRange: Codable, Equatable {
    var start: UInt32 = 50
    var end: UInt32 = 150
    var step: UInt32 = 10
    static let limit: UInt64 = 64

    var problem: String? {
        guard start > 0, start <= end, step > 0 else {
            return "起点和步长须为正整数，终点不能小于起点。"
        }
        guard UInt64((end - start) / step) + 1 <= Self.limit else {
            return "最多生成 \(Self.limit) 档。请增大步长或缩小范围。"
        }
        return nil
    }

    var fractions: [(UInt64, UInt64)] {
        guard problem == nil else { return [] }
        let count = (end - start) / step
        return (0...count).reversed().map { index in (UInt64(start + index * step), 100) }
    }
}

// MARK: - 用最简宽高比的整数倍保持比例，横屏和竖屏共用同一条计算路径。

extension VirtualMode {
    var scaled: [VirtualMode] { scaled(in: nil) }

    func scaled(in range: VirtualScaleRange?) -> [VirtualMode] {
        guard width > 0, height > 0 else { return [] }
        var steps = width
        var remainder = height
        while remainder != 0 {
            (steps, remainder) = (remainder, steps % remainder)
        }
        let fractions: [(UInt64, UInt64)] = range?.fractions ?? [
            (9, 10), (5, 6), (4, 5), (3, 4), (2, 3), (5, 8), (1, 2), (3, 8), (1, 3), (1, 4)
        ]
        var result: [VirtualMode] = []
        var seen: Set<UInt64> = [UInt64(steps)]
        for (numerator, denominator) in fractions {
            // 两个因子最多各占 32 位。先扩展为 64 位，再做四舍五入和尺寸换算。
            let step = (UInt64(steps) * numerator + denominator / 2) / denominator
            guard seen.insert(step).inserted,
                  let w = UInt32(exactly: UInt64(width / steps) * step),
                  let h = UInt32(exactly: UInt64(height / steps) * step),
                  w >= 200, h >= 200 else { continue }
            result.append(VirtualMode(width: w, height: h, refreshRate: refreshRate))
        }
        return result
    }
}
