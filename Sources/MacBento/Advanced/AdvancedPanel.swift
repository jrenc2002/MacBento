/**
 * [INPUT]: 读取设备、信号和摄像头区域。SignalSection 核对直连外屏当前传输色彩。EDRProbe 按需检测余量。仅识别到独立内建 XDR 时提供色表试用。Workspace 提供模拟合盖、内屏与模式试用。AwakeSession 按 UUID 保存防休眠规则。
 * [OUTPUT]: 对外提供 AdvancedPanel(displayID:) 详情页与 AdvancedConfirmation 确认窗。
 * [POS]: Advanced 的原生界面。按设备暴露操作和画面保护，在任一在线屏幕上提供重新连接入口。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
struct AdvancedPanel: View {
    let displayID: CGDirectDisplayID
    @EnvironmentObject private var workspace: Workspace
    @ObservedObject private var trial = DisplayTrial.shared
    @State private var status = AdvancedCapabilities()
    @State private var supportsXDR = false
    @State private var showDisconnect = false
    @State private var showSleep = false
    @State private var signal: DisplaySignal?
    @State private var signalRevision = 0
    @State private var cameraArea: CameraArea?

    private var display: DisplayInfo? { workspace.screens.first { $0.id == displayID } }

    var body: some View {
        Form {
            if let issue = trial.issue {
                Section {
                    HStack {
                        Label(issue, systemImage: "exclamationmark.triangle")
                        Spacer()
                        Button("关闭") { trial.issue = nil }
                    }
                }
            }
            presentation
            if let display {
                AdvancedProtection(screen: display, state: status, trial: workspace.trial) {
                    workspace.modeRecovery.update()
                }
            }
            if display?.builtIn == true { LidModeSection() }
            if let display, let peak = status.peakHeadroom, peak.isFinite, peak > 1 {
                EDRProbe(display: display)
                if supportsXDR { XDRSection(display: display) }
            }
            if let display, !display.builtIn {
                SignalSection(display: display, signal: signal, revision: signalRevision)
            }
            if let signal { signalSection(signal) }
            connection
            Section("睡眠") {
                if let display { DisplayAwakeToggle(display: display, session: .shared) }
                LabeledContent {
                    Button("全部睡眠…") { showSleep = true }
                } label: {
                    Label("所有显示器", systemImage: "moon")
                    Text("Mac 继续运行。按键或移动鼠标即可唤醒。")
                }
            }
            Section {
                HStack {
                    Button("打开系统显示设置") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    Spacer()
                    Button("重新检测", systemImage: "arrow.clockwise") { refresh() }
                }
            }
        }
        .formStyle(.grouped)
        .disabled(trial.busy && XDRTrial.current == nil)
        .onChange(of: displayID, initial: true) { refresh() }
        .onChange(of: display?.current) { cameraArea = display.flatMap(CameraArea.inspect) }
        .task(id: signalRevision) {
            guard let path = AdvancedDisplayAPI.signalPath(displayID), !trial.busy else { return }
            let revision = signalRevision
            let result = await Task.detached(priority: .utility) { DisplaySignal.read(at: path, revision: revision) }.value
            guard !Task.isCancelled, revision == signalRevision,
                  AdvancedDisplayAPI.signalPath(displayID) == path else { return }
            signal = result
        }
        .onChange(of: trial.busy) { if !trial.busy { refresh() } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            refresh()
        }
        .alert("要断开这台显示器吗？", isPresented: $showDisconnect) {
            Button("断开", role: .destructive) { trial.begin(.connected(false), for: displayID) }
            Button("取消", role: .cancel) {}
        } message: {
            Text("窗口会移到其他显示器。请在 \(DisplayPreview.timeout) 秒内确认，否则应用会尝试恢复连接。")
        }
        .alert("让所有显示器立即睡眠？", isPresented: $showSleep) {
            Button("睡眠") { trial.sleepAll() }
            Button("取消", role: .cancel) {}
        }
    }

    @ViewBuilder private var presentation: some View {
        Section {
            if let display, let cameraArea {
                CameraAreaToggle(display: display, modes: cameraArea, trial: workspace.trial)
            }
            if let angle = status.angle {
                Picker("旋转", selection: Binding(get: { angle }, set: { trial.begin(.rotation($0), for: displayID) })) {
                    ForEach([Int32(0), 90, 180, 270], id: \.self) { Text("\($0)°") }
                }
                .pickerStyle(.segmented)
                .disabled(!status.canRotate)
                if !status.canRotate {
                    Text("当前显示方式不支持旋转。").font(.caption).foregroundStyle(.secondary)
                }
            }
            if let hdr = status.hdr {
                Toggle("高动态范围（HDR）", isOn: Binding(get: { hdr }, set: { trial.begin(.hdr($0), for: displayID) }))
                    .disabled(!status.canSetHDR)
            } else {
                LabeledContent("高动态范围（HDR）", value: "当前模式未提供开关")
            }
            if let headroom = status.peakHeadroom, headroom > 0 {
                LabeledContent("理论最大 HDR 余量", value: String(format: "%.2f 倍", headroom))
                    .help("高光可达到标准白色亮度的最大倍数。")
            }
            if let selected = status.selectedMode, status.referenceModes.contains(where: { $0.id == selected }) {
                Picker("参考模式", selection: Binding(get: { selected }, set: { trial.begin(.reference($0), for: displayID) })) {
                    ForEach(status.referenceModes) { Text($0.name).tag($0.id) }
                }
            }
        } header: {
            Text("画面")
        } footer: {
            Text("更改后请在 \(DisplayPreview.timeout) 秒内确认。超时后应用会尝试恢复原设置。")
        }
    }

    private func signalSection(_ signal: DisplaySignal) -> some View {
        Section {
            if let transport = signal.transport { LabeledContent("连接方式", value: transport) }
            LabeledContent("输出信号", value: signal.timing)
            if !signal.candidates.isEmpty {
                DisclosureGroup("候选色彩格式（\(signal.candidates.count)）") {
                    ForEach(signal.candidates) { mode in
                        LabeledContent {
                            Text("\(mode.depth) · \(mode.range)")
                        } label: {
                            Text(mode.encoding)
                            Text([mode.transfer, mode.color, mode.compressed ? "需 DSC 压缩" : nil]
                                .compactMap { $0 }.joined(separator: " · "))
                        }
                        .textSelection(.enabled)
                    }
                }
            }
        } header: {
            Text("信号格式")
        } footer: {
            Text("这里列出驱动声明的候选格式。可读取当前格式的外屏会另外显示“传输色彩”。")
        }
    }

    @ViewBuilder private var connection: some View {
        Section("连接") {
            LabeledContent {
                Button("断开…", role: .destructive) { showDisconnect = true }
                    .disabled(status.disconnectReason != nil || status.angle == nil)
            } label: {
                Label("暂时断开这台显示器", systemImage: "display")
                Text(status.disconnectReason ?? "可在其他显示器的高级页中重新连接。退出应用时恢复。")
            }
            ForEach(trial.disconnected, id: \.uuid) { display in
                LabeledContent(display.name) {
                    Button("重新连接") { trial.reconnect(display) }
                }
            }
        }
    }

    private func refresh() {
        status = AdvancedDisplayAPI.snapshot(displayID)
        supportsXDR = display.map { XDRConditions.supports($0) && CGDisplayIsInMirrorSet(displayID) == 0 } ?? false
        cameraArea = display.flatMap(CameraArea.inspect)
        signal = nil
        signalRevision += 1
    }
}

@MainActor
private struct CameraAreaToggle: View {
    let display: DisplayInfo
    let modes: CameraArea
    @ObservedObject var trial: ModeTrial

    var body: some View {
        Toggle(isOn: Binding(get: { display.current == modes.full }, set: { enabled in
            guard CameraArea.inspect(display) == modes else {
                trial.error = "内建屏显示模式已变化。请刷新后重试。"
                return
            }
            trial.preview(enabled ? modes.full : modes.below, on: display)
        })) {
            Text("使用刘海两侧的显示区域")
            Text("开启使用完整高度（\(modes.full.size)），关闭后桌面移到摄像头下方（\(modes.below.size)）。")
        }
        .disabled(trial.pending)
    }
}

// MARK: - 确认窗不挂在即将消失的详情页上
@MainActor
struct AdvancedConfirmation: View {
    @ObservedObject var trial: DisplayTrial
    let display: String

    static func makePanel(trial: DisplayTrial, display: String) -> NSPanel {
        let content = NSHostingView(rootView: Self(trial: trial, display: display))
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: content.fittingSize),
                            styleMask: [.titled], backing: .buffered, defer: false)
        panel.title = "确认显示设置"
        panel.contentView = content
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.center()
        return panel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("保留「\(display)」的新设置？").font(.headline)
            if let name = trial.recoveringName {
                Text("画面保护 · \(name)").font(.headline)
                Text("还原或超时会停用该项保护。").foregroundStyle(.secondary)
            }
            Text("\(trial.seconds) 秒后自动尝试恢复原设置。").monospacedDigit()
            HStack {
                Spacer()
                Button("恢复原设置") { trial.revert() }.keyboardShortcut(.cancelAction)
                Button("保留") { trial.confirm() }.disabled(!trial.canConfirm).keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 360)
    }
}
