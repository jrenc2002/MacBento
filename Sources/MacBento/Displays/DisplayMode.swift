/**
 * [INPUT]: 使用 CoreGraphics 的逻辑尺寸、渲染尺寸和刷新率。
 * [OUTPUT]: DisplayMode 按尺寸分组去重，选择并格式化刷新率，按两档桌面各自的取整误差核对比例。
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
    var rate: String { Self.rateLabel(milliHz) }
    static func rateLabel(_ milliHz: Int) -> String {
        milliHz > 0 ? (Double(milliHz) / 1000).formatted(.number.precision(.fractionLength(0...3))) + " Hz" : "自动"
    }
    var title: String { size + (hiDPI ? "  HiDPI" : "") }

    func isScaleStep(from current: Self) -> Bool {
        guard hiDPI == current.hiDPI, min(width, height, current.width, current.height) > 0 else { return false }
        // 两档都可能在同一轴上取整半个像素。交叉相乘后同时计入两边误差，横竖屏和往返判断一致。
        let w = Double(width), h = Double(height)
        let otherW = Double(current.width), otherH = Double(current.height)
        return 2 * abs(w * otherH - otherW * h) <= max(w + otherW, h + otherH)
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
