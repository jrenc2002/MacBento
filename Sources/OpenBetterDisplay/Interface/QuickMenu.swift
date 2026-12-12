/**
 * [INPUT]: 读取 Workspace 的屏幕和模式，复用音量与亮度控制器。
 * [OUTPUT]: QuickMenu 提供菜单栏快捷调整、试用确认、内建屏恢复和主窗口入口。
 * [POS]: 菜单仅装载当前选择的显示器，避免同时探测所有外接屏。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct QuickMenu: View {
    @EnvironmentObject var workspace: Workspace
    @State private var selected: CGDirectDisplayID?

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            if let panel = workspace.missingPanel {
                Button {
                    workspace.page = .screen(panel.target.id)
                    workspace.openWindow?()
                } label: {
                    HStack {
                        Label(panel.target.name, systemImage: "laptopcomputer")
                        Spacer()
                        Text(panel.state.rawValue).foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
                Divider()
            }
            if let screen = workspace.screens.first(where: { $0.id == selected }) ?? workspace.screens.first {
                Picker("显示器", selection: Binding(get: { screen.id }, set: { selected = $0 })) {
                    ForEach(workspace.screens) { display in Text(display.name).tag(display.id) }
                }
                Group {
                    HardwareBrightness(screen: screen)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("软件亮度").font(.caption).foregroundStyle(.secondary)
                        Dimmer(screen: screen)
                    }
                    Divider()
                    ScaleControls(screen: screen, compact: true)
                }.id(screen.id)
                TrialBanner(trial: workspace.trial)
                Divider()
            }
            AudioQuickControls()
            Divider()
            HStack {
                Button("打开控制窗口") {
                    workspace.openWindow?()
                }
                Spacer()
                Button("恢复调光") { ColorController.shared.restoreAll() }
                Button("退出") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
        }.padding(16).frame(width: 344).fixedSize(horizontal: false, vertical: true)
    }
}
