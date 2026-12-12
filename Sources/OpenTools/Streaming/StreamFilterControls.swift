/**
 * [INPUT]: 绑定当前播放画面的 StreamVideoFilters，读取 StreamAdjustment 范围与单位
 * [OUTPUT]: StreamFilterControls 提供分组调节、单项还原、整体旁路与重置
 * [POS]: 仅编辑所选输出或新窗口默认值，不触发录屏请求或更换采集来源
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct StreamFilterControls: View {
    private enum Group: String, CaseIterable {
        case light = "光线", color = "色彩", detail = "细节", effect = "光效", pattern = "网纹", style = "风格"

        var controls: [StreamAdjustment] {
            switch self {
            case .light: [.brightness, .contrast, .exposure, .gamma, .highlight, .shadow]
            case .color: [.temperature, .hue, .saturation, .vibrance, .monochrome, .sepia]
            case .detail: [.sharpenLuminance, .unsharpMask, .noiseReduction, .gaussianBlur, .motionBlur]
            case .effect: [.bloomIntensity, .gloomIntensity, .vignette, .edges, .edgeWorkRadius, .colorPosterize]
            case .pattern: [.pixellateScale, .hexagonalPixellate, .crystallizeRadius, .pointillize,
                            .cmykHalftone, .dotScreen, .hatchedScreen, .lineScreen]
            case .style: []
            }
        }
    }

    @Binding var filters: StreamVideoFilters
    @State private var group = Group.light

    var body: some View {
        Section {
            Toggle("视频滤镜", isOn: $filters.enabled)
            if filters.enabled {
                Picker("调节类别", selection: $group) {
                    ForEach(Group.allCases, id: \.self) { category in
                        Text(category.rawValue).tag(category)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                ForEach(group.controls, id: \.self) { control in
                    slider(control)
                }
                switch group {
                case .color: Toggle("反色", isOn: $filters.invert)
                case .detail: Toggle("中值去噪", isOn: $filters.median)
                case .style: styles
                default: EmptyView()
                }
                Button("还原全部视频滤镜") { filters.reset() }
            }
        } footer: {
            Text("关闭视频滤镜会保留参数。还原视频滤镜不会更改基础色彩、三维色表和裁剪。")
        }
    }

    private func slider(_ control: StreamAdjustment) -> some View {
        let spec = control.spec
        let binding = Binding(get: { filters[control] }, set: { filters[control] = $0 })
        return HStack {
            Text(spec.label).frame(width: 100, alignment: .leading)
            Slider(value: binding, in: spec.range).accessibilityLabel(spec.label)
            if control.wholeNumbers && spec.neutral <= 1 && filters[control] == spec.neutral {
                Text("关闭").foregroundStyle(.secondary).frame(width: 65, alignment: .trailing)
            } else {
                TextField(spec.label, value: binding, format: .number.grouping(.never).precision(.fractionLength(0...3)))
                    .labelsHidden().multilineTextAlignment(.trailing).monospacedDigit().frame(width: 65)
            }
            Button { filters[control] = spec.neutral } label: {
                Image(systemName: "arrow.counterclockwise")
            }
            .buttonStyle(.borderless)
            .disabled(filters[control] == spec.neutral)
            .help("还原" + spec.label)
            .accessibilityLabel("还原" + spec.label)
        }
    }

    @ViewBuilder private var styles: some View {
        Toggle("漫画", isOn: $filters.comic)
        Toggle("热成像", isOn: $filters.thermal)
        Toggle("X 光", isOn: $filters.xRay)
        Toggle("照片效果", isOn: $filters.photoEffectEnabled)
        if filters.photoEffectEnabled {
            Picker("照片风格", selection: $filters.photoEffect) {
                ForEach(StreamVideoFilters.Photo.allCases, id: \.self) { photo in
                    Text(photo.rawValue).tag(photo)
                }
            }
        }
        Toggle("与滤镜前画面混合", isOn: $filters.blendModeEnabled)
        if filters.blendModeEnabled {
            Picker("混合模式", selection: $filters.blendMode) {
                ForEach(StreamVideoFilters.Blend.allCases, id: \.self) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            slider(.blendStrength).disabled(filters.blendMode == .none)
        }
    }
}
