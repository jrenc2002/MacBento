/**
 * [INPUT]: 接收已完成选区、像素映射和色表变换的有限范围图像
 * [OUTPUT]: StreamVideoFilters.apply 组合当前输出的调色、细节、风格与混合
 * [POS]: 仅构建已启用的 Core Image 操作，复用 StreamCanvas 的 Metal 绘图上下文
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreImage

extension StreamVideoFilters {
    func apply(to input: CIImage) -> CIImage {
        guard enabled else { return input }
        let bounds = input.extent
        var image = input

        // 空间滤镜用边缘像素补足采样范围，随后裁回原区域，避免模糊侵入留黑区。
        func spatial(_ name: String, _ arguments: [String: Any] = [:]) {
            image = image.clampedToExtent().applyingFilter(name, parameters: arguments).cropped(to: bounds)
        }

        func adjust(_ control: StreamAdjustment, _ name: String, _ key: String, edges: Bool = false) {
            guard let value = values[control] else { return }
            if edges { spatial(name, [key: value]) }
            else { image = image.applyingFilter(name, parameters: [key: value]) }
        }

        func pattern(_ control: StreamAdjustment, _ name: String, _ key: String) {
            guard let value = values[control] else { return }
            let center = CIVector(x: bounds.midX, y: bounds.midY)
            spatial(name, [key: value, kCIInputCenterKey: center])
        }

        // MARK: - 光线与色彩

        adjust(.exposure, "CIExposureAdjust", "inputEV")
        if values[.brightness] != nil || values[.contrast] != nil || values[.saturation] != nil {
            image = image.applyingFilter("CIColorControls", parameters: [
                kCIInputBrightnessKey: self[.brightness], kCIInputContrastKey: self[.contrast],
                kCIInputSaturationKey: self[.saturation]
            ])
        }
        if values[.highlight] != nil || values[.shadow] != nil {
            image = image.applyingFilter("CIHighlightShadowAdjust", parameters: [
                "inputHighlightAmount": self[.highlight], "inputShadowAmount": self[.shadow]
            ])
        }
        adjust(.gamma, "CIGammaAdjust", "inputPower")
        if let kelvin = values[.temperature] {
            image = image.applyingFilter("CITemperatureAndTint", parameters: [
                "inputNeutral": CIVector(x: 6500, y: 0), "inputTargetNeutral": CIVector(x: kelvin, y: 0)
            ])
        }
        adjust(.hue, "CIHueAdjust", kCIInputAngleKey)
        adjust(.vibrance, "CIVibrance", "inputAmount")
        if let amount = values[.monochrome] {
            image = image.applyingFilter("CIColorMonochrome", parameters: [
                kCIInputColorKey: CIColor(red: 0.5, green: 0.5, blue: 0.5),
                kCIInputIntensityKey: amount
            ])
        }
        adjust(.sepia, "CISepiaTone", kCIInputIntensityKey)
        if invert { image = image.applyingFilter("CIColorInvert") }

        // MARK: - 细节、光效与网纹

        if median { spatial("CIMedianFilter") }
        adjust(.noiseReduction, "CINoiseReduction", "inputNoiseLevel", edges: true)
        adjust(.sharpenLuminance, "CISharpenLuminance", kCIInputSharpnessKey, edges: true)
        adjust(.unsharpMask, "CIUnsharpMask", kCIInputIntensityKey, edges: true)
        adjust(.gaussianBlur, "CIGaussianBlur", kCIInputRadiusKey, edges: true)
        adjust(.motionBlur, "CIMotionBlur", kCIInputRadiusKey, edges: true)
        adjust(.bloomIntensity, "CIBloom", kCIInputIntensityKey, edges: true)
        adjust(.gloomIntensity, "CIGloom", kCIInputIntensityKey, edges: true)
        adjust(.vignette, "CIVignette", kCIInputIntensityKey)
        adjust(.edgeWorkRadius, "CIEdgeWork", kCIInputRadiusKey, edges: true)
        adjust(.edges, "CIEdges", kCIInputIntensityKey, edges: true)
        adjust(.colorPosterize, "CIColorPosterize", "inputLevels")
        pattern(.pixellateScale, "CIPixellate", kCIInputScaleKey)
        pattern(.hexagonalPixellate, "CIHexagonalPixellate", kCIInputScaleKey)
        pattern(.crystallizeRadius, "CICrystallize", kCIInputRadiusKey)
        pattern(.pointillize, "CIPointillize", kCIInputRadiusKey)
        pattern(.cmykHalftone, "CICMYKHalftone", kCIInputWidthKey)
        pattern(.dotScreen, "CIDotScreen", kCIInputWidthKey)
        pattern(.hatchedScreen, "CIHatchedScreen", kCIInputWidthKey)
        pattern(.lineScreen, "CILineScreen", kCIInputWidthKey)

        // MARK: - 风格与混合。强度为零时保留滤镜结果，满值时直接使用混合结果。

        if comic { spatial("CIComicEffect") }
        if thermal { image = image.applyingFilter("CIThermal") }
        if xRay { image = image.applyingFilter("CIXRay") }
        if photoEffectEnabled, let filter = photoEffect.filter {
            image = image.applyingFilter(filter)
        }
        guard blendModeEnabled, let mode = blendMode.filter, self[.blendStrength] > 0 else { return image }
        let mixed = image.applyingFilter(mode, parameters: [kCIInputBackgroundImageKey: input])
        guard self[.blendStrength] < 1 else { return mixed }
        return image.applyingFilter("CIDissolveTransition", parameters: [
            kCIInputTargetImageKey: mixed, kCIInputTimeKey: self[.blendStrength]
        ])
    }
}
