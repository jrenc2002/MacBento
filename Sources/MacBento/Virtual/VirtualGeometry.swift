/**
 * [INPUT]: 读取首选模式、HiDPI、尺寸单位和百分比边界。
 * [OUTPUT]: VirtualMode 提供共用比例约分，VirtualSize 按首选模式换算物理尺寸，VirtualScaleRange 按百分比或最简比例倍数生成有界档位。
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

// MARK: - 百分比从起点累加。比例倍数以零为锚点，修改边界时保留重叠区间的档位。

struct VirtualScaleRange: Codable, Equatable {
    enum Unit: String, Codable { case percent, multiple }

    var start: UInt32 = 50
    var end: UInt32 = 150
    var step: UInt32 = 10
    var unit: Unit?
    static let limit: UInt64 = 64

    enum Issue: String, Error {
        case bounds = "起点和步长须为正整数，终点不能小于起点。"
        case empty = "范围内没有对应的比例倍数。请扩大范围或减小步长。"
        case count = "最多生成 64 档。请增大步长或缩小范围。"
    }

    func values(for divisor: UInt32) -> Result<[UInt64], Issue> {
        guard start > 0, start <= end, step > 0, divisor > 0 else { return .failure(.bounds) }
        let base = UInt64(divisor)
        let increment = UInt64(step)
        if unit == .multiple {
            // ceil(a / b) 写成 (a - 1) / b + 1，两个 32 位因子的乘积不会溢出。
            let span = 100 * increment
            let first = (base * UInt64(start) - 1) / span + 1
            let last = base * UInt64(end) / span
            guard last >= first else { return .failure(.empty) }
            guard last - first < Self.limit else { return .failure(.count) }
            return .success((first...last).reversed().map { $0 * increment })
        }
        let count = UInt64((end - start) / step)
        guard count < Self.limit else { return .failure(.count) }
        return .success((0...count).reversed().map { index in
            (base * (UInt64(start) + index * increment) + 50) / 100
        })
    }

    func problem(for primary: VirtualMode) -> String? {
        if case .failure(let issue) = values(for: primary.divisor) { return issue.rawValue }
        return nil
    }
}

// MARK: - 用最简宽高比的整数倍保持比例，横屏和竖屏共用同一条计算路径。

extension VirtualMode {
    var divisor: UInt32 { Self.divisor(width, height) }

    static func divisor(_ width: UInt32, _ height: UInt32) -> UInt32 {
        var a = width
        var b = height
        while b != 0 { (a, b) = (b, a % b) }
        return a
    }

    var scaled: [VirtualMode] { scaled(in: nil) }

    func scaled(in range: VirtualScaleRange?) -> [VirtualMode] {
        guard width > 0, height > 0 else { return [] }
        let steps = divisor
        let multiples: [UInt64]
        if let range {
            guard case .success(let values) = range.values(for: steps) else { return [] }
            multiples = values
        } else {
            let fractions: [(UInt64, UInt64)] = [
                (9, 10), (5, 6), (4, 5), (3, 4), (2, 3), (5, 8), (1, 2), (3, 8), (1, 3), (1, 4)
            ]
            multiples = fractions.map { (UInt64(steps) * $0 + $1 / 2) / $1 }
        }
        var result: [VirtualMode] = []
        var seen: Set<UInt64> = [UInt64(steps)]
        for step in multiples {
            guard seen.insert(step).inserted,
                  let w = UInt32(exactly: UInt64(width / steps) * step),
                  let h = UInt32(exactly: UInt64(height / steps) * step),
                  w >= 200, h >= 200 else { continue }
            result.append(VirtualMode(width: w, height: h, refreshRate: refreshRate))
        }
        return result
    }
}
