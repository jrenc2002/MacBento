/**
 * [INPUT]: MediaKeys 提供独立亮度与声音偏好、辅助功能授权和系统事件源状态。
 * [OUTPUT]: MediaKeySection 在快捷键页选择亮度通道、音量接管和按需授权，显示中断与重试入口。
 * [POS]: 设置页只提交用户选择。开启系统媒体键不更改自定快捷键、设备状态或系统键位映射。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct MediaKeySection: View {
    @ObservedObject var keys: MediaKeys

    var body: some View {
        Section {
            Picker("亮度键", selection: option(\.brightness)) {
                ForEach(MediaKeyOptions.Brightness.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Toggle("用 MacBento 调节音量和静音", isOn: option(\.audio))
            if keys.options.brightness == .combined {
                Text("请先在概览启用组合亮度，并移动一次滑块。")
                    .font(.callout).foregroundStyle(.secondary)
            }
            switch keys.status {
            case .off: EmptyView()
            case .listening:
                Label("正在接收所选媒体键", systemImage: "checkmark.circle").foregroundStyle(.secondary)
            case .permission:
                LabeledContent("需要辅助功能权限，当前由系统接收") {
                    Button("请求授权…") { WindowAccess.requestAccess() }
                    Button("重新检查") { keys.refresh() }
                }
            case .unavailable, .interrupted:
                LabeledContent(keys.status == .interrupted ? "系统已中断接收" : "无法接收媒体键，请检查辅助功能权限") {
                    Button("重试") { keys.refresh() }
                }
            }
        } header: {
            Text("键盘顶排媒体键")
        } footer: {
            Text("默认由 macOS 接收。开启后使用下方的目标和步长，按住 ⇧⌥ 可微调。若设备不支持所选方式，请改回系统控制。")
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if keys.status == .permission || keys.status == .listening { keys.refresh() }
        }
    }

    private func option<Value>(_ path: WritableKeyPath<MediaKeyOptions, Value>) -> Binding<Value> {
        Binding(get: { keys.options[keyPath: path] }, set: { value in
            var next = keys.options
            next[keyPath: path] = value
            keys.configure(next)
        })
    }
}
