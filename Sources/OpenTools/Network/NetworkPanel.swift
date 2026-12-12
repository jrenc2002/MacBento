/**
 * [INPUT]: 用户选择协议并填写地址。Receiver 读取 HTTP 设备，TVControls 连接遥控电视。
 * [OUTPUT]: NetworkPanel 提供主区声音和电源控制，按设备协议展示配对入口。
 * [POS]: Network 的用户入口。编辑地址即清除旧状态，避免误控另一台设备。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
struct NetworkPanel: View {
    @AppStorage("receiver.kind") private var kind = Receiver.Kind.musicCast
    @AppStorage("receiver.host") private var host = ""
    @State private var state: Receiver.State?
    @State private var busy = false
    @State private var volume = 0.0
    @State private var error: String?
    @State private var standby = false

    var body: some View {
        Form {
            Section {
                Picker("设备类型", selection: $kind) {
                    ForEach(Receiver.Kind.allCases, id: \.self) { Text($0.rawValue) }
                }
                TextField("局域网地址", text: $host, prompt: Text("192.168.1.20"))
                    .textContentType(.URL)
                    .autocorrectionDisabled()
                    .onSubmit { if !kind.remote { refresh() } }
                if !kind.remote {
                    HStack {
                        if busy { ProgressView().controlSize(.small) }
                        Spacer()
                        Button(state == nil ? "读取设备" : "刷新状态") { refresh() }
                            .disabled(host.isEmpty)
                            .buttonStyle(.borderedProminent)
                    }
                }
            } header: {
                Label("局域网设备", systemImage: "network")
            } footer: {
                switch kind {
                case .musicCast: Text("仅支持开启 Yamaha Extended Control v1 的接收机主区。网络待机关闭时，无法远程开机。")
                case .jointSpace: Text("仅支持 Philips JointSpace v1。需要配对或加密连接的电视无法使用此接口。")
                case .webOS: Text("请在电视上开启 LG Connect。部分固件限制第三方遥控权限。")
                case .tizen: Text("仅支持提供局域网遥控接口的三星 Tizen 电视。首次连接请在电视上确认。")
                }
            }

            if kind.remote { TVControls(kind: kind, host: host) }

            if let error {
                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
            }

            if !kind.remote, let state {
                if let on = state.power {
                    LabeledContent("电源", value: on ? "已开机" : "待机中")
                    Button(on ? "进入待机…" : "开机") {
                        if on { standby = true } else { refresh(.power(true)) }
                    }
                    .confirmationDialog("将接收机主区切换到待机？", isPresented: $standby) {
                        Button("进入待机", role: .destructive) { refresh(.power(false)) }
                    } message: {
                        Text("主区的声音和视频会中断。")
                    }
                }

                if state.power != false {
                    playback(state)
                }
            }
            Section("连接说明") {
                if !kind.remote {
                    Text("使用设备上显示的 IPv4 地址。仅在可信局域网内使用，指令通过明文 HTTP 发送。")
                }
                Text("本机会记住上次填写的地址。打开此页时不会连接设备。")
            }
            .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .disabled(busy)
        .onChange(of: kind) { reset() }
        .onChange(of: host) { reset() }
    }

    @ViewBuilder
    private func playback(_ state: Receiver.State) -> some View {
        Section("播放") {
            if let level = state.volume {
                LabeledContent("音量") {
                    Slider(value: $volume,
                           in: Double(level.range.lowerBound)...Double(level.range.upperBound),
                           step: Double(level.step)) { editing in
                        if !editing, Int(volume) != level.value { refresh(.volume(Int(volume))) }
                    }
                    .accessibilityLabel("设备音量")
                    Text("\(Int(volume)) / \(level.range.upperBound)").monospacedDigit()
                }
            }
            if let muted = state.muted {
                Toggle("静音", isOn: Binding(get: { muted }, set: { refresh(.mute($0)) }))
            }
            if !state.choices.isEmpty {
                LabeledContent("输入源") {
                    Menu(state.input?.uppercased() ?? "选择输入源") {
                        ForEach(state.choices, id: \.self) { name in
                            Button(name.uppercased()) { refresh(.input(name)) }
                                .disabled(name == state.input)
                        }
                    }
                    .fixedSize()
                }
            } else if let input = state.input {
                LabeledContent("输入源", value: input.uppercased())
            }
            if state.volume == nil && state.muted == nil {
                Text("设备当前未开放音量或静音控制。").foregroundStyle(.secondary)
            }
        }
    }

    private func reset() {
        state = nil
        error = nil
    }

    private func refresh(_ command: Receiver.Change? = nil) {
        guard !busy else { return }
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                let receiver = try Receiver(host: host, kind: kind)
                let updated = try await receiver.refresh(after: command, state: state)
                state = updated
                if let level = updated.volume { volume = Double(level.value) }
            } catch {
                state = nil
                let reason = error is DecodingError ? Receiver.Failure.incompatible.localizedDescription :
                    error.localizedDescription
                self.error = command == nil ? reason : "未确认设备状态。请刷新后核对。\n" + reason
            }
        }
    }
}
