/**
 * [INPUT]: 接收单个输出窗口上的参数与开关
 * [OUTPUT]: StreamVideoFilters 以值保存独立参数，StreamAdjustment 统一单位、默认值和范围
 * [POS]: 只影响输出画面，不参与采集请求匹配，不改变系统色彩和导入的色表
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

enum StreamAdjustment: String, CaseIterable {
    case brightness, contrast, exposure, gamma, highlight, shadow
    case temperature, hue, saturation, vibrance, monochrome, sepia
    case sharpenLuminance, unsharpMask, noiseReduction, gaussianBlur, motionBlur
    case bloomIntensity, gloomIntensity, vignette, edgeWorkRadius, edges, colorPosterize
    case pixellateScale, hexagonalPixellate, crystallizeRadius, pointillize
    case cmykHalftone, dotScreen, hatchedScreen, lineScreen, blendStrength

    var spec: (label: String, range: ClosedRange<Double>, neutral: Double) {
        switch self {
        case .brightness: ("亮度", -1...1, 0)
        case .contrast: ("对比度", 0.25...4, 1)
        case .exposure: ("曝光（EV）", -10...10, 0)
        case .gamma: ("伽马", 0.25...4, 1)
        case .highlight: ("高光", 0.3...1, 1)
        case .shadow: ("阴影", -1...1, 0)
        case .temperature: ("色温（K）", 2000...12000, 6500)
        case .hue: ("色相（弧度）", -Double.pi...Double.pi, 0)
        case .saturation: ("饱和度", 0...2, 1)
        case .vibrance: ("自然饱和度", -1...1, 0)
        case .monochrome: ("单色", 0...1, 0)
        case .sepia: ("棕褐色", 0...1, 0)
        case .sharpenLuminance: ("亮度锐化", 0...2, 0)
        case .unsharpMask: ("反差锐化", 0...1, 0)
        case .noiseReduction: ("降噪", 0...0.1, 0)
        case .gaussianBlur: ("高斯模糊", 0...100, 0)
        case .motionBlur: ("运动模糊", 0...100, 0)
        case .bloomIntensity: ("光晕", 0...1, 0)
        case .gloomIntensity: ("暗光", 0...1, 0)
        case .vignette: ("暗角", -1...1, 0)
        case .edgeWorkRadius: ("轮廓半径", 0...20, 0)
        case .edges: ("边缘强度", 0...10, 0)
        case .colorPosterize: ("色阶分离", 1...30, 1)
        case .pixellateScale: ("像素化", 1...100, 1)
        case .hexagonalPixellate: ("六边形像素", 1...100, 1)
        case .crystallizeRadius: ("晶格", 0...100, 0)
        case .pointillize: ("点彩", 0...100, 0)
        case .cmykHalftone: ("四色半调", 1...100, 1)
        case .dotScreen: ("圆点网纹", 1...50, 1)
        case .hatchedScreen: ("交叉网纹", 1...50, 1)
        case .lineScreen: ("线条网纹", 1...50, 1)
        case .blendStrength: ("混合强度", 0...1, 1)
        }
    }

    var wholeNumbers: Bool {
        switch self {
        case .temperature, .colorPosterize, .pixellateScale, .hexagonalPixellate, .crystallizeRadius,
             .pointillize, .cmykHalftone, .dotScreen, .hatchedScreen, .lineScreen: true
        default: false
        }
    }
}

struct StreamVideoFilters: Equatable {
    enum Photo: String, CaseIterable {
        case none = "无", noir = "黑白", chrome = "铬黄", instant = "即显"
        case fade = "褪色", transfer = "怀旧", process = "冲印"

        var filter: String? {
            switch self {
            case .none: nil
            case .noir: "CIPhotoEffectNoir"
            case .chrome: "CIPhotoEffectChrome"
            case .instant: "CIPhotoEffectInstant"
            case .fade: "CIPhotoEffectFade"
            case .transfer: "CIPhotoEffectTransfer"
            case .process: "CIPhotoEffectProcess"
            }
        }
    }

    enum Blend: String, CaseIterable {
        case none = "无", multiply = "正片叠底", screen = "滤色", overlay = "叠加"
        case softLight = "柔光", hardLight = "强光", difference = "差值", exclusion = "排除"
        case color = "颜色", hue = "色相", saturation = "饱和度", luminosity = "明度"

        var filter: String? {
            switch self {
            case .none: nil
            case .multiply: "CIMultiplyBlendMode"
            case .screen: "CIScreenBlendMode"
            case .overlay: "CIOverlayBlendMode"
            case .softLight: "CISoftLightBlendMode"
            case .hardLight: "CIHardLightBlendMode"
            case .difference: "CIDifferenceBlendMode"
            case .exclusion: "CIExclusionBlendMode"
            case .color: "CIColorBlendMode"
            case .hue: "CIHueBlendMode"
            case .saturation: "CISaturationBlendMode"
            case .luminosity: "CILuminosityBlendMode"
            }
        }
    }

    var enabled = false
    var invert = false
    var median = false
    var comic = false
    var thermal = false
    var xRay = false
    var photoEffectEnabled = false
    var photoEffect = Photo.noir
    var blendModeEnabled = false
    var blendMode = Blend.multiply
    private(set) var values: [StreamAdjustment: Double] = [:]

    subscript(_ control: StreamAdjustment) -> Double {
        get { values[control] ?? control.spec.neutral }
        set {
            guard newValue.isFinite else { return }
            let spec = control.spec
            let value = min(spec.range.upperBound, max(spec.range.lowerBound, newValue))
            let adjusted = control.wholeNumbers ? value.rounded() : value
            values[control] = adjusted == spec.neutral ? nil : adjusted
        }
    }

    mutating func reset() {
        self = StreamVideoFilters(enabled: enabled)
    }
}
