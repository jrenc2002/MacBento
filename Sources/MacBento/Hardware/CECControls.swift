/**
 * [INPUT]: HardwareForm 提供当前外屏快照。用户点按后 DisplayHardware 检测或复核设备并发送命令。
 * [OUTPUT]: CECControls 显示本次连接状态。CECRemote 提供音量键和需要确认的电视输入选择。
 * [POS]: 独立于 DDC 读数。失去连接或离开页面时清除本次检测。发送结果不推断电视状态。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct CECControls: View {
    private enum Request: Equatable {
        case detect
        case send(CECCommand, CECConnection)
    }

    let display: DisplayInfo
    @State private var link: CECConnection?
    @State private var request: Request?
    @State private var message: String?
    @State private var error: String?

    var body: some View {
        Section {
            HStack {
                Label("HDMI 电视遥控", systemImage: "appletvremote.gen4")
                Spacer()
                if request != nil { ProgressView().controlSize(.small) }
                Button(link == nil ? "检测连接" : "重新检测", systemImage: "cable.connector") {
                    link = nil
                    request = .detect
                }
            }
            if let link {
                CECRemote(name: display.name, address: link.addressText, logicalAddress: link.logicalAddress,
                          input: link.input) { command in
                    request = .send(command, link)
                }
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            } else if let message {
                Text(message).foregroundStyle(.secondary)
            }
        } header: {
            Text("HDMI-CEC · 实验功能")
        } footer: {
            Text("仅支持一台外接屏。请先在电视上开启 HDMI-CEC。检测只读取现有通道。")
        }
        .disabled(request != nil)
        .task(id: request) {
            guard let request else { return }
            error = nil
            message = nil
            defer { if !Task.isCancelled { self.request = nil } }
            do {
                switch request {
                case .detect:
                    let result = try await DisplayHardware.cecConnection(for: display.id, expectedUUID: display.uuid)
                    try Task.checkCancellation()
                    link = result
                case let .send(command, target):
                    guard target == link, target.uuid == display.uuid,
                          target.displayID == display.id else { throw CECError.changed }
                    try await DisplayHardware.sendCEC(command, to: target)
                    try Task.checkCancellation()
                    message = "通道已发送。请在电视上核对结果。"
                }
            } catch {
                guard !Task.isCancelled else { return }
                link = nil
                self.error = error.localizedDescription
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            if link != nil || request != nil {
                reset()
                error = "桌面已变化，请重新检测。"
            }
        }
        .onDisappear { reset() }
    }

    private func reset() {
        request = nil
        link = nil
        message = nil
        error = nil
    }
}

struct CECRemote: View {
    let name: String
    let address: String
    let logicalAddress: UInt8
    let input: Int?
    let send: (CECCommand) -> Void
    @State private var selected = 1
    @State private var confirming = false

    var body: some View {
        LabeledContent("Mac 连接位置", value: input.map { "HDMI \($0)" } ?? address)
        LabeledContent("物理地址 · 播放地址", value: "\(address) · \(logicalAddress)")
        LabeledContent("电视音量") {
            Button("降低", systemImage: "speaker.wave.1") { send(.volumeDown) }
            Button("提高", systemImage: "speaker.wave.3") { send(.volumeUp) }
            Button("切换静音", systemImage: "speaker.slash") { send(.toggleMute) }
        }
        HStack {
            Picker("电视输入", selection: $selected) {
                ForEach(1...15, id: \.self) { Text("HDMI \($0)").tag($0) }
            }
            Button("切换…") { confirming = true }
        }
        .alert("切换「\(name)」到 HDMI \(selected)？", isPresented: $confirming) {
            Button("取消", role: .cancel) {}
            Button("切换输入") { send(.hdmi(selected)) }
        } message: {
            Text("Mac 画面会在切换到其他输入时消失。请确保能用电视遥控器切回。")
        }
        Text("编号为可发送的选项。请按电视的实际端口选择。")
            .font(.callout).foregroundStyle(.secondary)
    }
}
