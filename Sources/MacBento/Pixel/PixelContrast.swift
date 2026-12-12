/**
 * [INPUT]: PixelColor 提供八位不透明 sRGB 分量。取色页指定本次替换前景还是背景。
 * [OUTPUT]: PixelContrast 保留两色和选中位置。TextContrastRule 按 WCAG 2.2 判断原始比值。
 * [POS]: Pixel 的纯值换算。预览和判断共用同一对颜色，不写最近记录。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

extension PixelColor {
    // MARK: - WCAG 2.2 相对亮度。先还原线性分量，再按通道加权。
    var relativeLuminance: Double {
        func linear(_ channel: UInt8) -> Double {
            let value = Double(channel) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
}

struct PixelContrast {
    enum Target: String {
        case foreground = "前景", background = "背景"
    }

    var target = Target.foreground
    var foreground: PixelColor
    var background: PixelColor

    init(recent: [PixelColor] = []) {
        foreground = recent.first ?? PixelColor(red: 0, green: 0, blue: 0)
        background = recent.dropFirst().first ?? PixelColor(red: 255, green: 255, blue: 255)
    }

    mutating func select(_ color: PixelColor) {
        switch target {
        case .foreground: foreground = color
        case .background: background = color
        }
    }

    mutating func swapColors() {
        (foreground, background) = (background, foreground)
    }

    var ratio: Double {
        let a = foreground.relativeLuminance, b = background.relativeLuminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}

enum TextContrastRule {
    case regularAA, regularAAA, largeAA, largeAAA

    var minimum: Double {
        switch self {
        case .largeAA: 3
        case .regularAA, .largeAAA: 4.5
        case .regularAAA: 7
        }
    }

    func passes(_ ratio: Double) -> Bool { ratio >= minimum }
}
