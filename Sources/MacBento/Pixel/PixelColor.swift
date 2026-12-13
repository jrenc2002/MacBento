/**
 * [INPUT]: 手填的 HEX 或 RGB 文本，以及已转换到 sRGB 空间的三个浮点分量。
 * [OUTPUT]: PixelColor 用同一组八位分量生成 HEX、RGB、HSL、CSS、SwiftUI、AppKit 和 0–1 RGB。PixelPalette 按最近使用顺序去重。
 * [POS]: Pixel 的换算和会话记录。不接触屏幕、剪贴板或磁盘。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Combine
import Foundation

struct PixelColor: Hashable {
    let red, green, blue: UInt8

    init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    init?(sRGBRed r: Double, green g: Double, blue b: Double) {
        guard r.isFinite, g.isFinite, b.isFinite else { return nil }
        func channel(_ value: Double) -> UInt8 {
            UInt8((max(0, min(1, value)) * 255).rounded())
        }
        self.init(red: channel(r), green: channel(g), blue: channel(b))
    }

    // MARK: - 十六进制只接受三位或六位。十进制分量只能用逗号或空格分隔。
    init?(_ input: String) {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = text.hasPrefix("#") ? text.dropFirst() : text[...]
        if [3, 6].contains(digits.utf8.count), digits.allSatisfy({ $0.isASCII && $0.isHexDigit }) {
            let hex = digits.count == 3 ? digits.map { "\($0)\($0)" }.joined() : String(digits)
            guard let value = UInt32(hex, radix: 16) else { return nil }
            self.init(red: UInt8(value >> 16), green: UInt8((value >> 8) & 255), blue: UInt8(value & 255))
            return
        }
        let fields: Substring
        if text.prefix(4).lowercased() == "rgb(", text.hasSuffix(")") {
            fields = text.dropFirst(4).dropLast()
        } else {
            fields = text[...]
        }
        let parts = fields.contains(",")
            ? fields.split(separator: ",", omittingEmptySubsequences: false)
            : fields.split(whereSeparator: \.isWhitespace)
        guard parts.count == 3 else { return nil }
        func channel(_ token: Substring) -> UInt8? {
            let number = token.trimmingCharacters(in: .whitespacesAndNewlines)
            guard (1...3).contains(number.utf8.count), number.allSatisfy({ $0.isASCII && $0.isNumber })
            else { return nil }
            return UInt8(number)
        }
        guard let r = channel(parts[0]), let g = channel(parts[1]), let b = channel(parts[2]) else { return nil }
        self.init(red: r, green: g, blue: b)
    }

    var hex: String { String(format: "#%02X%02X%02X", red, green, blue) }
    var rgb: String { "rgb(\(red), \(green), \(blue))" }

    // MARK: - 代码使用明确的 sRGB 色域。六位小数可无损还原每个八位通道。
    enum CodeFormat: String, CaseIterable {
        case css = "CSS"
        case swiftUI = "SwiftUI"
        case appKit = "AppKit"
        case unitRGB = "0–1 RGB"
    }

    func code(_ format: CodeFormat) -> String {
        func unit(_ value: UInt8) -> String {
            (Double(value) / 255).formatted(.number.locale(Locale(identifier: "en_US_POSIX"))
                .precision(.fractionLength(0...6)))
        }
        var r: String { unit(red) }
        var g: String { unit(green) }
        var b: String { unit(blue) }
        switch format {
        case .swiftUI: return "Color(.sRGB, red: \(r), green: \(g), blue: \(b))"
        case .appKit: return "NSColor(srgbRed: \(r), green: \(g), blue: \(b), alpha: 1)"
        case .unitRGB: return "\(r), \(g), \(b)"
        case .css: return "color: \(hex);"
        }
    }

    // MARK: - 保留两位小数。复制的 CSS 在不同系统区域下都使用小数点。
    var hsl: String {
        let r = Double(red), g = Double(green), b = Double(blue)
        let high = max(r, g, b), low = min(r, g, b)
        let delta = high - low, sum = high + low
        let saturation = delta == 0 ? 0 : delta / (255 - abs(sum - 255))
        var hue = 0.0
        if delta > 0 {
            if high == r { hue = (g - b) / delta }
            else if high == g { hue = 2 + (b - r) / delta }
            else { hue = 4 + (r - g) / delta }
            if hue < 0 { hue += 6 }
        }
        func decimal(_ value: Double) -> String {
            value.formatted(.number.locale(Locale(identifier: "en_US_POSIX")).precision(.fractionLength(0...2)))
        }
        return "hsl(\(decimal(hue * 60)), \(decimal(saturation * 100))%, \(decimal(sum * 100 / 510))%)"
    }
}

@MainActor
final class PixelPalette: ObservableObject {
    static let shared = PixelPalette()
    @Published private(set) var colors: [PixelColor] = []

    func select(_ color: PixelColor) {
        colors = [color] + colors.filter { $0 != color }.prefix(11)
    }

    func clear() { colors.removeAll() }
}
