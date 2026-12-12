/**
 * [INPUT]: 从父视图接收 CGDirectDisplayID，从 DisplayHardware 读取真实硬件能力。
 * [OUTPUT]: 提供 HardwarePanel(displayID:) 原生分组表单。
 * [POS]: Hardware 的用户入口。按屏幕隔离草稿，合并连续拖动，写入后重新读取。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct HardwarePanel: View {
    let displayID: CGDirectDisplayID

    var body: some View {
        HardwareForm(id: displayID).id(displayID)
    }
}

private struct HardwareForm: View {
    let id: CGDirectDisplayID
    @State private var snapshot: HardwareSnapshot?
    @State private var busy = false
    @State private var message: String?
    @State private var input: UInt16?

    var body: some View {
        Form {
            Section {
                HStack {
                    Label(connection, systemImage: "display")
                    Spacer()
                    if busy { ProgressView().controlSize(.small) }
                    Button("重新读取", systemImage: "arrow.clockwise") {
                        Task { await reload() }
                    }
                    .disabled(busy)
                }
                if let message {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let snapshot {
                controls(snapshot).disabled(busy)
            }
        }
        .formStyle(.grouped)
        .task { await reload() }
        .alert("切换显示器输入源？", isPresented: Binding(
            get: { input != nil }, set: { if !$0 { input = nil } }
        ), presenting: input) { target in
            Button("切换") {
                Task { await reload { try await DisplayHardware.selectInput(target, for: id) } }
            }
            Button("取消", role: .cancel) {}
        } message: { target in
            Text("切换到 \(Self.name(target)) 后，这台 Mac 的画面会消失。请用显示器上的按键切回。")
        }
    }

    private var connection: String {
        guard let snapshot else { return busy ? "正在读取显示器" : "硬件控制不可用" }
        if snapshot.appleBrightness == nil { return "外接显示器 · DDC/CI" }
        return snapshot.controls.isEmpty ? "Apple 背光" : "Apple 背光与 DDC/CI"
    }

    @ViewBuilder
    private func controls(_ state: HardwareSnapshot) -> some View {
        if state.brightness != nil || state.controls[.contrast] != nil {
            Section("画面") {
                if let value = state.brightness {
                    level("亮度", icon: "sun.max", value: value, feature: .brightness)
                }
                if let value = state.controls[.contrast]?.fraction {
                    level("对比度", icon: "circle.lefthalf.filled", value: value, feature: .contrast)
                }
            }
        }
        if state.controls[.volume] != nil || state.controls[.mute] != nil {
            Section("显示器扬声器") {
                if let value = state.controls[.volume]?.fraction {
                    level("音量", icon: "speaker.wave.2", value: value, feature: .volume)
                }
                if let mute = state.controls[.mute] {
                    Toggle("静音", isOn: Binding(get: { mute.current == 1 }, set: { muted in
                        Task { await reload { try await DisplayHardware.setMuted(muted, for: id) } }
                    }))
                }
            }
        }
        if let current = state.controls[.input]?.current {
            Section {
                LabeledContent("当前输入源", value: Self.name(current))
                LabeledContent("手动切换") {
                    Menu("选择接口") {
                        ForEach(Self.inputs, id: \.0) { code, name in
                            Button(name) { input = code }.disabled(current == code)
                        }
                    }
                    .fixedSize()
                }
            } header: {
                Text("输入源")
            } footer: {
                Text("列表采用标准接口编号。请按显示器上的接口标识选择。")
            }
        }
    }

    private func level(_ title: String, icon: String, value: Double, feature: DDCFeature) -> some View {
        HardwareLevel(title: title, icon: icon, value: value) { draft in
            await reload { try await DisplayHardware.setLevel(draft, feature: feature, for: id) }
        }
    }

    @MainActor
    private func reload(_ change: (() async throws -> Void)? = nil) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        message = nil
        do {
            try await change?()
            snapshot = try await DisplayHardware.snapshot(for: id)
        } catch is CancellationError {
            return
        } catch {
            message = error.localizedDescription
            if change == nil { snapshot = nil }
        }
    }

    private static let inputs: [(UInt16, String)] = [
        (0x0F, "DisplayPort 1"), (0x10, "DisplayPort 2"),
        (0x11, "HDMI 1"), (0x12, "HDMI 2"),
        (0x03, "DVI 1"), (0x04, "DVI 2"), (0x01, "VGA 1"), (0x02, "VGA 2")
    ]

    private static func name(_ code: UInt16) -> String {
        inputs.first { $0.0 == code }?.1 ?? String(format: "接口 0x%02X", code)
    }
}

// --- 保持滑块流畅。只提交停止拖动后的最终读数。 ---
private struct HardwareLevel: View {
    let title: String
    let icon: String
    let value: Double
    let commit: (Double) async -> Void
    @State private var draft: Double?
    @State private var dragging = false

    var body: some View {
        LabeledContent {
            Slider(value: Binding(get: { draft ?? value }, set: { draft = $0 }), in: 0...1,
                   step: 0.01, onEditingChanged: { dragging = $0 })
                .accessibilityLabel(title)
                .frame(maxWidth: 270)
            Text((draft ?? value).formatted(.percent.precision(.fractionLength(0))))
                .monospacedDigit()
                .frame(width: 52, alignment: .trailing)
        } label: {
            Label(title, systemImage: icon)
        }
        .task(id: dragging ? nil : draft) {
            guard !dragging, let pending = draft else { return }
            do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
            await commit(pending)
            if draft == pending { draft = nil }
        }
    }
}
