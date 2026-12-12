/**
 * [INPUT]: 系统模式标志指出原生渲染尺寸和默认桌面模式。DisplayInfo 提供等比例的真实档位。ScaleLimits 筛选桌面范围。
 * [OUTPUT]: ScaleReference 逐轴核实原生像素和默认模式。ScalePresentation 给概览和菜单提供相同的方向、百分比和分辨率。
 * [POS]: 用筛选前的全部档位确定方向和估算基准，避免调整范围或移回范围时反向。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation
import IOKit.graphics

struct ScaleReference: Codable, Equatable {
    private(set) var nativeWidth: Int?
    private(set) var nativeHeight: Int?
    private(set) var defaultWidth: Int?
    private(set) var defaultHeight: Int?
    private(set) var defaultPixelWidth: Int?
    private(set) var defaultPixelHeight: Int?

    mutating func record(_ mode: DisplayMode, flags: UInt32) {
        // 系统能为多个刷新率返回同一标志。若某轴互相矛盾，用 0 标记该轴不可用。
        func combine(_ current: Int?, _ width: Int) -> Int {
            guard width > 0 else { return 0 }
            return current == nil || current == width ? width : 0
        }
        if flags & UInt32(kDisplayModeNativeFlag) != 0 {
            nativeWidth = combine(nativeWidth, mode.pixelWidth)
            nativeHeight = combine(nativeHeight, mode.pixelHeight)
        }
        if flags & UInt32(kDisplayModeDefaultFlag) != 0 {
            defaultWidth = combine(defaultWidth, mode.width)
            defaultHeight = combine(defaultHeight, mode.height)
            defaultPixelWidth = combine(defaultPixelWidth, mode.pixelWidth)
            defaultPixelHeight = combine(defaultPixelHeight, mode.pixelHeight)
        }
    }
}

enum ScaleUnit: String, CaseIterable {
    case dimensions, desktop, magnification

    var title: String {
        switch self {
        case .dimensions: "分辨率"
        case .desktop: "桌面比例"
        case .magnification: "界面放大率"
        }
    }

    static func key(_ uuid: String) -> String { "scaleUnit." + uuid }
    static func load(_ uuid: String, from defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: key(uuid)).flatMap(Self.init(rawValue:)) ?? .dimensions
    }
}

struct ScalePresentation {
    let modes: [DisplayMode]
    let unit: ScaleUnit
    let reference: Int
    let estimated: Bool
    static let minimumSteps = 12

    let showsPercentage: Bool

    init(_ screen: DisplayInfo, unit: ScaleUnit, limits: ScaleLimits = .init()) {
        let steps = screen.scaleSteps
        let magnify = unit == .magnification
        let width = magnify ? screen.scaleReference?.nativeWidth : screen.scaleReference?.defaultWidth
        if let width, width > 0 {
            reference = width
            estimated = false
        } else {
            reference = steps.map { magnify ? $0.pixelWidth : $0.width }.max() ?? 0
            estimated = true
        }
        self.unit = unit
        // 少量档位沿用实际尺寸和原来的移动方向，概览仍显示所选比例与依据。
        showsPercentage = unit != .dimensions && steps.count >= Self.minimumSteps && reference > 0
        let visible = limits.filtered(steps, current: screen.current)
        modes = magnify && showsPercentage ? visible.reversed() : visible
    }

    var reversed: Bool { showsPercentage && unit == .magnification }
    var leading: String { reversed ? "空间更多" : "文字更大" }
    var trailing: String { reversed ? "文字更大" : "空间更多" }

    func fraction(_ mode: DisplayMode) -> Double? {
        guard reference > 0, mode.width > 0 else { return nil }
        switch unit {
        case .dimensions: return nil
        case .desktop: return Double(mode.width) / Double(reference)
        case .magnification: return Double(reference) / Double(mode.width)
        }
    }

    func percentage(_ mode: DisplayMode) -> String? {
        guard let value = fraction(mode) else { return nil }
        return (estimated ? "≈" : "") + value.formatted(.percent.precision(.fractionLength(0...1)))
    }

    func label(_ mode: DisplayMode) -> String {
        guard showsPercentage, let value = percentage(mode) else { return mode.size }
        return value + " · " + mode.size
    }
}
