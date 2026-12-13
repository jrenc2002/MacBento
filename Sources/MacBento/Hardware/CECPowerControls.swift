/**
 * [INPUT]: CECControls 提供本次直连电视身份和需复核的请求入口。CECPowerSession 保存联动规则。
 * [OUTPUT]: CECPowerControls 分开确认手动指令和联动授权。CECPowerRules 允许离线取消授权。
 * [POS]: 显示请求结果，不推断电视状态。界面显示和移除授权均不访问硬件。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct CECPowerControls: View {
    private struct Prompt {
        let action: CECPower
        let automatic: Bool
    }

    let name: String
    let target: CECPowerTarget
    @ObservedObject var session: CECPowerSession
    let send: (CECPower) -> Void
    let enable: (CECPower) -> Void
    @State private var prompt: Prompt?
    @State private var error: String?

    private var rule: CECPowerRule? { session.rule(for: target.uuid) }

    var body: some View {
        LabeledContent("电视电源") {
            ForEach(CECPower.allCases, id: \.self) { action in
                Button("\(action.title)…") { prompt = Prompt(action: action, automatic: false) }
            }
        }
        .alert("确认控制「\(name)」？", isPresented: Binding(
            get: { prompt != nil }, set: { if !$0 { prompt = nil } }
        ), presenting: prompt) { item in
            Button("取消", role: .cancel) {}
            Button(item.automatic ? "开启\(item.action.title)联动" : "请求\(item.action.title)") {
                if item.automatic { enable(item.action) }
                else { send(item.action) }
            }
        } message: { item in
            let action = item.action
            let warning = action == .standby
                ? "待机会让电视画面消失。请确保能用遥控器重新开机。"
                : "电视可自行切换输入。通道断开时需用遥控器开机。"
            if item.automatic {
                let event = action == .standby ? "睡眠" : "唤醒"
                Text("应用运行且 Mac \(event)时，将自动请求电视\(action.title)。\(warning)")
            } else {
                Text("现在请求电视\(action.title)。\(warning)")
            }
        }

        if let rule, rule.target != target {
            LabeledContent("连接与原授权不同") {
                Button("移除原授权") { session.remove(rule) }
            }
        } else {
            Toggle("Mac 睡眠时让电视待机", isOn: option(.standby))
            Toggle("Mac 唤醒时唤醒电视", isOn: option(.wake))
        }
        Text("仅跟随整机睡眠与唤醒。若 macOS 已控制电视电源，请关闭联动。")
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        if let error {
            Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
        } else if rule != nil, let status = session.status {
            Text(status).font(.callout).foregroundStyle(.secondary)
        }
    }

    private func option(_ action: CECPower) -> Binding<Bool> {
        Binding(get: { rule?.actions.contains(action) == true }, set: { value in
            error = nil
            if value { prompt = Prompt(action: action, automatic: true) }
            else {
                do { try session.set(false, action: action, target: target, name: name) }
                catch { self.error = error.localizedDescription }
            }
        })
    }
}

// MARK: - 设备离线或检测通道失效时仍可停止联动。
struct CECPowerRules: View {
    @ObservedObject var session: CECPowerSession

    init(session: CECPowerSession) { self.session = session }
    init() { self.init(session: .shared) }

    var body: some View {
        if !session.rules.isEmpty {
            Section("HDMI-CEC 电视电源联动") {
                ForEach(session.rules) { rule in
                    LabeledContent {
                        Button("停止联动") { session.remove(rule) }
                    } label: {
                        Text(rule.name).lineLimit(1)
                        Text("\(rule.summary) · \(String(rule.id.prefix(8)))")
                    }
                }
                if let status = session.status { Text(status).foregroundStyle(.secondary) }
                Text("停止联动只移除这台电视的授权。重新开启请到外接屏的“硬件”页。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
