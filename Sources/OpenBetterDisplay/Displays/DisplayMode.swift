/**
 * [INPUT]: 使用 CoreGraphics 的逻辑尺寸、渲染尺寸和刷新率。
 * [OUTPUT]: DisplayMode 按尺寸分组去重，并为每个分辨率选出最接近当前刷新率的模式。
 * [POS]: 显示器列表、快捷键和命令行共用的纯值模型，避免保存只在本次连接有效的模式编号。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation
import CoreGraphics

struct DisplayMode: Hashable, Identifiable, Codable {
    let width, height, pixelWidth, pixelHeight, milliHz: Int
    var id: String { "\(width)x\(height)-\(pixelWidth)x\(pixelHeight)-\(milliHz)" }
    var hiDPI: Bool { pixelWidth > width && pixelHeight > height }
    var size: String { "\(width) × \(height)" }
    var pixels: String { "\(pixelWidth) × \(pixelHeight)" }
    var rate: String {
        milliHz > 0 ? (Double(milliHz) / 1000).formatted(.number.precision(.fractionLength(0...3))) + " Hz" : "自动"
    }
    var title: String { size + (hiDPI ? "  HiDPI" : "") }

    func isScaleStep(from current: Self) -> Bool {
        guard hiDPI == current.hiDPI, height > 0, current.height > 0 else { return false }
        // 允许非整数缩放后约一个像素的取整误差。
        let expected = Double(height) * Double(current.width) / Double(current.height)
        return abs(Double(width) - expected) <= 1
    }

    func sameScale(as other: DisplayMode) -> Bool {
        width == other.width && height == other.height &&
        pixelWidth == other.pixelWidth && pixelHeight == other.pixelHeight
    }

    static func choices(_ modes: [Self], near current: Self) -> [Self] {
        struct Scale: Hashable {
            let width, height, pixelWidth, pixelHeight: Int
        }
        func rank(_ mode: Self) -> (Int, Int) {
            (abs(mode.milliHz - current.milliHz), -mode.milliHz)
        }
        var best: [Scale: Self] = [:]
        for mode in modes + [current] {
            let key = Scale(width: mode.width, height: mode.height,
                            pixelWidth: mode.pixelWidth, pixelHeight: mode.pixelHeight)
            if let previous = best[key], rank(previous) <= rank(mode) { continue }
            best[key] = mode
        }
        return best.values.sorted {
            ($0.width, $0.height, -$0.pixelWidth, -$0.pixelHeight) <
            ($1.width, $1.height, -$1.pixelWidth, -$1.pixelHeight)
        }
    }
}

extension DisplayMode {
    init(_ source: CGDisplayMode) {
        self.init(width: source.width, height: source.height,
                  pixelWidth: source.pixelWidth, pixelHeight: source.pixelHeight,
                  milliHz: Int((source.refreshRate * 1000).rounded()))
    }
}
