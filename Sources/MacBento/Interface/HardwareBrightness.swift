/**
 * [INPUT]: DisplayHardware 按需读取背光和量化误差。ColorController 提供当前软件亮度。Workspace 写入并通知其他面板。
 * [OUTPUT]: HardwareBrightness 显示独立硬件滑块和按屏可选的组合滑块。只在结束拖动时提交读写请求。
 * [POS]: 概览只保存组合开关与范围。调节范围不写设备。硬件和软件分量分开设置时不捏造组合读数。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct HardwareBrightness: View {
    @EnvironmentObject private var workspace: Workspace
    @ObservedObject private var color = ColorController.shared
    let screen: DisplayInfo
    @State private var options: BrightnessOptions
    @State private var sample: BacklightSample?
    @State private var saving = false
    @State private var draft: (control: Control, value: Double)?
    @State private var refresh = 0
    @State private var error: String?
    @State private var loading = true

    private enum Control: String { case hardware = "硬件亮度", combined = "组合亮度" }
    private struct Request: Equatable {
        let id: CGDirectDisplayID
        let uuid: String
        let revision: Int
    }

    init(screen: DisplayInfo) {
        self.screen = screen
        _options = State(initialValue: BrightnessOptions.load(screen.uuid, apple: AppleBacklight.accepts(screen.id)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let sample {
                slider(.hardware, value: sample.level)
            } else {
                LabeledContent("硬件亮度", value: loading ? "正在读取…" : "设备未返回亮度")
                    .foregroundStyle(.secondary)
            }
            if let error { Text(error).foregroundStyle(.red).font(.caption) }
        }
        .onReceive(workspace.backlightChanges) { id in
            if id == screen.id && draft == nil && !saving { refresh += 1 }
        }
        .task(id: Request(id: screen.id, uuid: screen.uuid, revision: refresh)) {
            loading = true
            let value = try? await DisplayHardware.backlight(for: screen.id)
            guard !Task.isCancelled else { return }
            if draft == nil { sample = value }
            loading = false
        }
        if sample != nil || options.enabled {
            Toggle("启用组合亮度", isOn: $options.enabled)
                .disabled(saving)
                .onChange(of: options) { options.save(screen.uuid) }
            if options.enabled, let sample {
                let position = sample.position(on: options.mapping, software: color.brightness(for: screen.id))
                slider(.combined, value: position)
                if let draft, draft.control == .combined, let pair = options.mapping.levels(at: draft.value) {
                    Text("松开后将背光设为 \(percent(pair.hardware))，软件亮度设为 \(percent(pair.software))。")
                        .font(.callout).monospacedDigit().foregroundStyle(.secondary)
                } else if sample.level + sample.tolerance < options.mapping.minimum {
                    Text("背光低于下限。移动组合滑块会将背光提高到至少 \(percent(options.mapping.minimum))。")
                        .font(.callout).foregroundStyle(.secondary)
                } else if position == nil {
                    Text("两路亮度已单独调节。移动组合滑块可重新同步。")
                        .font(.callout).foregroundStyle(.secondary)
                }
                DisclosureGroup("调节范围") {
                    setting("切换点", value: $options.mapping.switchover, range: 0.01...0.99)
                    setting("硬件下限", value: $options.mapping.minimum, range: 0...0.99)
                    Text("低于切换点时保持背光下限，用软件继续调暗。组合亮度仅调节此屏。硬件下限设为零时，部分屏幕会完全熄灭。")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .disabled(saving)
            }
        }
    }

    private func setting(_ name: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        LabeledContent(name) {
            Slider(value: value, in: range, step: 0.0025)
                .accessibilityLabel(name).frame(maxWidth: 228)
            Text(percent(value.wrappedValue))
                .monospacedDigit().frame(width: 72, alignment: .trailing)
        }
    }

    private func percent(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0...2)))
    }

    private func slider(_ control: Control, value: Double?) -> some View {
        let shown = draft?.control == control ? draft?.value : value
        let label = shown?.formatted(.percent.precision(.fractionLength(0))) ?? "手动"
        return LabeledContent(control.rawValue) {
            HStack(spacing: 10) {
                Image(systemName: "sun.min").foregroundStyle(.secondary)
                Slider(value: Binding(get: { shown ?? options.mapping.switchover },
                                      set: { draft = (control, $0) })) { editing in
                    if !editing { save() }
                }
                .accessibilityLabel(control.rawValue).accessibilityValue(label)
                .disabled(saving)
                Image(systemName: "sun.max.fill").foregroundStyle(.secondary)
                Text(label).monospacedDigit().frame(width: 42, alignment: .trailing)
            }.frame(maxWidth: 345)
        }
    }

    private func save() {
        guard let requested = draft, !saving else { return }
        draft = nil
        guard DisplayCatalog.identity(screen.id) == screen.uuid else { refresh += 1; return }
        saving = true
        error = nil
        Task {
            defer { saving = false; refresh += 1 }
            do {
                switch requested.control {
                case .hardware: try await workspace.setLevel(requested.value, feature: .brightness, on: screen.id)
                case .combined: try await workspace.setCombined(requested.value, on: screen, options: options)
                }
            } catch { self.error = error.localizedDescription }
        }
    }
}
