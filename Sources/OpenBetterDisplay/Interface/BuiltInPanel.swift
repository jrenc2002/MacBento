/**
 * [INPUT]: Workspace 提供内建屏快照和铰链角度，DisplayTrial 执行用户发起的重连并核对读数。
 * [OUTPUT]: BuiltInPanel 展示离线原因，引导用户开盖、取消镜像或重新连接。
 * [POS]: 只有内建屏缺席时才显示。重连后由 ControlWindow 切回正常控制页。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct BuiltInPanel: View {
    @EnvironmentObject private var workspace: Workspace
    @ObservedObject private var trial = DisplayTrial.shared
    let panel: BuiltInRecovery

    var body: some View {
        ContentUnavailableView {
            Label(panel.target.name, systemImage: "laptopcomputer")
        } description: {
            Text(description)
            if let angle = panel.lid.angle {
                Text("铰链角度  \(angle)°")
            }
            if let issue = trial.issue {
                Text(issue).foregroundStyle(.red)
            }
        } actions: {
            if trial.busy {
                ProgressView().controlSize(.small)
            } else {
                HStack {
                    Button("重新检测") { workspace.refresh() }
                    if panel.state == .disconnected {
                        Button("重新连接") { trial.reconnect(panel.target) }
                            .buttonStyle(.borderedProminent)
                    } else if panel.state == .mirrored {
                        Button("排列与镜像") { workspace.page = .layout }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
        }
        .onChange(of: trial.busy) { if !trial.busy { workspace.refresh() } }
    }

    private var description: String {
        switch panel.state {
        case .closed: "屏盖已合上。打开屏盖后可重新检测内建显示屏。"
        case .mirrored: "内建显示屏正在镜像。取消镜像后可单独调整分辨率。"
        case .disconnected: "内建显示屏已断开。重新连接后可调节亮度和分辨率。连接时桌面布局会改变。"
        case .unavailable: "macOS 暂未提供独立桌面。请打开屏盖，在系统显示器设置中检查连接。"
        }
    }
}
