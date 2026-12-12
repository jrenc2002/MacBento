/**
 * [INPUT]: Workspace 提供内建屏快照和模拟合盖开关。DisplayTrial 在手动重连前核对屏盖。
 * [OUTPUT]: BuiltInPanel 解释缺席原因，提供合盖设置与当前可执行的恢复操作。
 * [POS]: 只在内建屏没有独立桌面时显示。重连后由 ControlWindow 切回正常控制页。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct BuiltInPanel: View {
    @EnvironmentObject private var workspace: Workspace
    @ObservedObject private var trial = DisplayTrial.shared
    let panel: BuiltInRecovery

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Image(systemName: "laptopcomputer").font(.largeTitle).foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(panel.target.name).font(.headline)
                        Text(panel.state.rawValue).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if trial.busy {
                        ProgressView().controlSize(.small)
                    } else if panel.state == .disconnected {
                        Button("重新连接") { trial.reconnect(panel.target) }
                            .buttonStyle(.borderedProminent)
                    } else if panel.state == .mirrored {
                        Button("排列与镜像") { workspace.page = .layout }
                    }
                }.padding(.vertical, 6)
                if let issue = trial.issue { Text(issue).foregroundStyle(.red) }
            } footer: {
                Text(description)
            }
            LidModeSection()
        }
        .formStyle(.grouped)
        .onChange(of: trial.busy) { if !trial.busy { workspace.refresh() } }
    }

    private var description: String {
        switch panel.state {
        case .closed: "打开屏盖后可重新检测内建显示屏。"
        case .mirrored: "内建显示屏正在镜像。取消镜像后可单独调整分辨率。"
        case .disconnected: "重新连接后可调节亮度和分辨率。连接时桌面布局会改变。"
        case .unavailable: "macOS 暂未提供独立桌面。请打开屏盖，在系统显示器设置中检查连接。"
        }
    }
}
