/**
 * [INPUT]: 读取 Workspace 的屏幕和模式，复用音量与亮度控制器。
 * [OUTPUT]: QuickMenu 提供菜单栏快捷调整、试用确认和主窗口入口。
 * [POS]: 菜单仅装载当前选择的显示器，避免同时探测所有外接屏。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct QuickMenu: View {
    @EnvironmentObject var workspace: Workspace
    @Environment(\.openWindow) private var openWindow
    @State private var selected: CGDirectDisplayID?

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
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
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "controls")
                }
                Spacer()
                Button("恢复调光") { ColorController.shared.restoreAll() }
                Button("退出") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
        }.padding(16).frame(width: 344)
    }
}
