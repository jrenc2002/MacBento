/**
 * [INPUT]: 从父视图接收 CGDirectDisplayID 和 Workspace 分组控制与背光变化通知，从 DisplayHardware 读取真实硬件能力。
 * [OUTPUT]: 提供硬件表单，按真实读数展示 Apple 自动亮度、物理亮度、环境光和 DDC 控制。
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
    @EnvironmentObject private var workspace: Workspace
    let id: CGDirectDisplayID
    @State private var snapshot: HardwareSnapshot?
    @State private var appleReport: AppleBrightnessReport?
    @State private var busy = false
    @State private var message: String?
    @State private var input: UInt16?
    @State private var capabilities: DDCCapabilities?
    @State private var colors: [DDCFeature: DDCReading]?
    @State private var query = "10"
    @State private var answer: String?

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
            if let appleReport {
                appleControls(appleReport).disabled(busy)
            }
            if CGDisplayIsBuiltin(id) == 0 {
                advanced.disabled(busy)
            }
        }
        .formStyle(.grouped)
        .task { await reload() }
        .onReceive(workspace.backlightChanges) { display in
            if display == id && !busy { Task { await reload() } }
        }
        .alert("切换显示器输入源？", isPresented: Binding(
            get: { input != nil }, set: { if !$0 { input = nil } }
        ), presenting: input) { target in
            Button("切换") {
                Task { await reload { try await DisplayHardware.selectInput(target, for: id) } }
            }
            Button("取消", role: .cancel) {}
        } message: { target in
            Text("切换到 \(DDCInput.name(target)) 后，这台 Mac 的画面会消失。请用显示器上的按键切回。")
        }
    }

    private var connection: String {
        guard let snapshot else { return busy ? "正在读取显示器" : "硬件控制不可用" }
        if snapshot.appleBrightness == nil { return "外接显示器 · DDC/CI" }
        return snapshot.controls.isEmpty ? "Apple 背光" : "Apple 背光与 DDC/CI"
    }

    @ViewBuilder
    private func appleControls(_ report: AppleBrightnessReport) -> some View {
        if let enabled = report.autoBrightness {
            Section {
                if report.canSetAutoBrightness {
                    Toggle("自动调节亮度", isOn: Binding(get: { enabled }, set: { next in
                        Task { await reload { try await DisplayHardware.setAutoBrightness(next, for: id) } }
                    }))
                } else {
                    LabeledContent("自动调节亮度", value: enabled ? "已开启" : "已关闭")
                }
            } footer: {
                Text("开启后，macOS 会根据环境光调节这台显示器的背光。")
            }
        }
        if report.nits != nil || report.ambientLux != nil || report.edrHeadroom != nil ||
            report.linearBrightness != nil || (snapshot?.appleBrightness == nil && report.brightness != nil) {
            Section {
                if snapshot?.appleBrightness == nil, let brightness = report.brightness {
                    LabeledContent("系统亮度", value: brightness.formatted(.percent.precision(.fractionLength(1))))
                }
                if let linear = report.linearBrightness {
                    LabeledContent("线性亮度", value: linear.formatted(.percent.precision(.fractionLength(1))))
                }
                if let nits = report.nits {
                    LabeledContent("物理亮度", value: "\(nits.formatted(.number.precision(.fractionLength(0...2)))) 尼特")
                }
                if let lux = report.ambientLux {
                    LabeledContent("环境光照度", value: "\(lux.formatted(.number.precision(.fractionLength(0...2)))) 勒克斯")
                }
                if let headroom = report.edrHeadroom {
                    LabeledContent("扩展动态范围余量", value: "\(headroom.formatted(.number.precision(.fractionLength(0...2)))) 倍")
                }
            } header: {
                Text("Apple 亮度报告")
            } footer: {
                Text("读数来自系统。点按「重新读取」更新报告。")
            }
        }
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
                LabeledContent("当前输入源", value: DDCInput.name(current))
                let reported = capabilities?.inputs ?? []
                LabeledContent(reported.isEmpty ? "手动切换" : "显示器报告的接口") {
                    Menu("选择接口") {
                        ForEach(reported.isEmpty ? DDCInput.standard : reported, id: \.self) { code in
                            Button(DDCInput.name(code)) { input = code }.disabled(current == code)
                        }
                    }
                    .fixedSize()
                }
            } header: {
                Text("输入源")
            } footer: {
                if capabilities == nil {
                    Text("手动列表使用标准编号。点按下方「读取能力」查看此屏报告的接口。")
                } else if capabilities?.inputs.isEmpty == true {
                    Text("此屏未报告接口列表。请按显示器标识手动选择。")
                }
            }
        }
    }

    private func level(_ title: String, icon: String, value: Double, feature: DDCFeature) -> some View {
        HardwareLevel(title: title, icon: icon, value: value) { draft in
            await reload { try await workspace.setLevel(draft, feature: feature, on: id) }
        }
    }

    @ViewBuilder
    private var advanced: some View {
        Section("显示器能力") {
            HStack {
                Button("读取能力", systemImage: "list.bullet.rectangle") {
                    Task {
                        await perform {
                            capabilities = nil
                            capabilities = try await DisplayHardware.capabilities(for: id)
                        }
                    }
                }
                Button("读取硬件颜色", systemImage: "paintpalette") {
                    Task {
                        await perform {
                            colors = nil
                            colors = try await DisplayHardware.colorLevels(for: id)
                        }
                    }
                }
            }
            if let caps = capabilities {
                if let model = caps.model { LabeledContent("显示器型号", value: model) }
                if let version = caps.version { LabeledContent("MCCS 协议版本", value: version) }
                if !caps.inputs.isEmpty {
                    LabeledContent("输入接口", value: caps.inputs.map(DDCInput.name).joined(separator: "、"))
                }
                DisclosureGroup("控制码与原始声明") {
                    Text(caps.codes.map { String(format: "%02X", $0) }.joined(separator: " "))
                    Text(caps.raw)
                }
                .font(.system(.callout, design: .monospaced))
                .textSelection(.enabled)
            }
            if colors?.isEmpty == true {
                Text("未读到硬件增益或黑电平。").foregroundStyle(.secondary)
            }
        }
        if let colors {
            colorSection("增益", DDCFeature.gains, colors)
            colorSection("黑电平", DDCFeature.blackLevels, colors)
        }
        Section {
            HStack {
                Text("控制码")
                Spacer()
                Text("0x").foregroundStyle(.secondary)
                TextField("10", text: $query)
                    .labelsHidden()
                    .frame(width: 55)
                    .monospaced()
                    .onChange(of: query) { answer = nil }
                Button("只读查询") {
                    guard let code = UInt8(query, radix: 16) else { return }
                    Task {
                        await perform {
                            answer = nil
                            let value = try await DisplayHardware.readVCP(code, for: id)
                            answer = "当前值 \(value.current) · 最大值字段 \(value.maximum)"
                        }
                    }
                }
                .disabled(query.count != 2 || !query.allSatisfy(\.isHexDigit))
            }
            if let answer { Text(answer).monospacedDigit().textSelection(.enabled) }
        } header: {
            Text("手动查询 VCP")
        } footer: {
            Text("输入两位十六进制控制码。10 代表亮度，60 代表输入源。")
        }
    }

    @ViewBuilder
    private func colorSection(_ title: String, _ features: [DDCFeature], _ readings: [DDCFeature: DDCReading]) -> some View {
        if features.contains(where: { readings[$0] != nil }) {
            Section("硬件\(title)") {
                ForEach(Array(features.enumerated()), id: \.element) { index, feature in
                    if let value = readings[feature]?.fraction {
                        let channel = ["红色", "绿色", "蓝色"][index]
                        HardwareLevel(title: channel, icon: "circle.fill", value: value) { draft in
                            await perform {
                                try await DisplayHardware.setLevel(draft, feature: feature, for: id)
                                colors = try await DisplayHardware.colorLevels(for: id)
                            }
                        }
                    }
                }
            }
        }
    }

    @MainActor
    private func reload(_ change: (() async throws -> Void)? = nil) async {
        await perform {
            do { try await change?() }
            catch {
                await refreshAppleReport()
                throw error
            }
            await refreshAppleReport()
            do { snapshot = try await DisplayHardware.snapshot(for: id) }
            catch {
                snapshot = nil
                colors = nil
                capabilities = nil
                answer = nil
                throw error
            }
            if change == nil, colors != nil {
                colors = try await DisplayHardware.colorLevels(for: id)
            }
        }
    }

    @MainActor
    private func refreshAppleReport() async {
        guard AppleBacklight.accepts(id) else {
            appleReport = nil
            return
        }
        appleReport = try? await DisplayHardware.appleBrightnessReport(for: id)
    }

    @MainActor
    private func perform(_ work: () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        message = nil
        do { try await work() }
        catch is CancellationError { return }
        catch { message = error.localizedDescription }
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
