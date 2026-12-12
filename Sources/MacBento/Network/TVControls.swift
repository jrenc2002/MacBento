/**
 * [INPUT]: NetworkPanel 提供设备类型和地址，TVRemote 提供连接状态。
 * [OUTPUT]: TVControls 提供配对、忘记凭据、音量、输入源和遥控按键。
 * [POS]: 在选择设备或端口时绑定新会话。首次连接和关机均由用户主动触发。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
struct TVControls: View {
    let kind: Receiver.Kind
    let host: String
    @StateObject private var remote = TVRemote()
    @State private var secure = true
    @State private var power = false
    @State private var forget = false

    private var endpoint: TVProtocol? {
        try? TVProtocol(device: Receiver(host: host, kind: kind), secure: secure)
    }

    var body: some View {
        Section {
            Picker("连接方式", selection: $secure) {
                Text("加密连接").tag(true)
                Text("旧机型明文连接").tag(false)
            }
            .disabled(remote.phase != .idle)
            if !secure {
                Label("明文连接会在局域网传送配对凭据。仅限可信网络。", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
            if let endpoint {
                connection(endpoint)
            } else {
                Text("请输入局域网 IPv4 地址，无需协议或端口。").foregroundStyle(.secondary)
            }
            if let message = remote.notice {
                Text(message).foregroundStyle(.secondary)
            }
        } header: {
            Text("电视遥控")
        } footer: {
            Text("配对凭据按连接方式分别保存在系统钥匙串。加密连接要求系统信任电视证书。")
        }
        .onDisappear { remote.disconnect() }
        .onChange(of: host) { reset() }
        .onChange(of: kind) { reset() }
        .onChange(of: secure) { remote.disconnect() }

        if remote.phase == .ready {
            controls
        }
    }

    private func reset() {
        remote.disconnect()
        secure = true
        power = false
        forget = false
    }

    @ViewBuilder
    private func connection(_ endpoint: TVProtocol) -> some View {
        HStack {
            Text("端口 \(String(endpoint.port))").foregroundStyle(.secondary)
            Spacer()
            switch remote.phase {
            case .idle:
                Button("清除配对…") { forget = true }
                    .confirmationDialog("删除此地址和端口的本机凭据？", isPresented: $forget) {
                        Button("清除配对", role: .destructive) { remote.forget(endpoint) }
                    }
                Button("连接并配对") { remote.connect(endpoint) }.buttonStyle(.borderedProminent)
            case .pairing:
                ProgressView().controlSize(.small)
                Text("请在电视上允许连接")
                Button("取消") { remote.disconnect() }
            case .ready:
                Label("已连接", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                Button("断开") { remote.disconnect() }
            }
        }
    }

    @ViewBuilder
    private var controls: some View {
        Section("声音") {
            if let level = remote.volume {
                LabeledContent("电视音量", value: String(level))
            }
            HStack {
                Button("减小音量") { remote.send(.quieter) }
                Button("增大音量") { remote.send(.louder) }
                Spacer()
                if kind == .tizen {
                    Button("切换静音") { remote.send(.mute) }
                } else {
                    Button("静音") { remote.send(.mute) }.disabled(remote.muted == true)
                    Button("恢复声音") { remote.send(.unmute) }.disabled(remote.muted == false)
                    Button("刷新") { remote.send(.volume) }
                }
            }
        }
        Section("电视") {
            if kind == .tizen {
                HStack {
                    Button("信号源") { remote.send(.source) }
                    Button("主页") { remote.send(.home) }
                    Button("返回") { remote.send(.back) }
                    Spacer()
                    Button("左") { remote.send(.left) }
                    Button("上") { remote.send(.up) }
                    Button("下") { remote.send(.down) }
                    Button("右") { remote.send(.right) }
                    Button("确认") { remote.send(.enter) }
                }
                Text("按键只发送指令。请在电视上确认结果。").foregroundStyle(.secondary)
            } else if !remote.inputs.isEmpty {
                Menu("切换输入源") {
                    ForEach(remote.inputs.keys.sorted(), id: \.self) { id in
                        Button(remote.inputs[id] ?? id) { remote.send(.input(id)) }
                    }
                }
            }
            Button("关闭电视…") { power = true }
                .confirmationDialog("向当前电视发送电源指令？", isPresented: $power) {
                    Button("关闭电视", role: .destructive) { remote.send(.power) }
                } message: {
                    Text("电视画面会中断。关机后需要使用电视遥控器重新开机。")
                }
        }
    }
}
