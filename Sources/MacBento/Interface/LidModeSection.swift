/**
 * [INPUT]: Workspace 持有 LidModeController。WindowVisibility 报告角度行所在窗口的可见性。
 * [OUTPUT]: LidModeSection 分开显示模拟合盖开关与无外屏睡眠复选框，并提供角度与手动检测。
 * [POS]: Interface 只报告可见性。控制器决定单次检测或持续采样，离页与窗口隐藏均撤销显示需求。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct LidModeSection: View {
    @EnvironmentObject private var workspace: Workspace

    var body: some View {
        LidModeControls(mode: workspace.lidMode)
    }
}

private struct LidModeControls: View {
    @ObservedObject var mode: LidModeController

    var body: some View {
        Section {
            Toggle("模拟合盖", isOn: Binding(get: { mode.enabled }, set: { mode.setEnabled($0) }))
                .toggleStyle(.switch)
                .disabled(!mode.enabled && mode.reading?.angle == nil)
            Toggle("无外接屏时让内屏睡眠", isOn: $mode.sleepWhenAlone)
                .toggleStyle(.checkbox)
                .disabled(!mode.enabled)
            LabeledContent("铰链角度") {
                Text(status).monospacedDigit()
                Button("重新检测") { mode.refresh() }
            }
            .background(WindowVisibility { mode.setShowingAngle($0) })
            .onDisappear { mode.setShowingAngle(false) }
            if let reading = mode.reading, reading.angle != nil,
               let powerClosed = reading.powerClosed, powerClosed != reading.closed {
                Label(powerClosed ? "系统电源标志为合盖，以角度为准。" : "系统电源标志为开盖，以角度为准。",
                      systemImage: "info.circle")
                    .foregroundStyle(.secondary)
            }
            if let message = mode.message {
                Text(message).foregroundStyle(.secondary)
            }
        } header: {
            Text("屏盖")
        } footer: {
            Text("外接屏独立显示时，合盖只关闭内建屏。没有外接屏时，默认保持内屏原状。勾选后仅让内屏睡眠，电脑继续运行。")
        }
    }

    private var status: String {
        guard let reading = mode.reading else { return "尚未检测" }
        let angle = reading.angle.map { "\($0)°" } ?? "未读到角度"
        guard let closed = reading.closed else { return angle }
        return angle + (closed ? "  ·  屏盖已合上" : "  ·  屏盖已打开")
    }
}
