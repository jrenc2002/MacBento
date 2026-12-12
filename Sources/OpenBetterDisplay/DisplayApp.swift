/**
 * [INPUT]: 命令行参数决定启动方式。SwiftUI 驱动窗口与菜单栏，AppKit 通知退出。
 * [OUTPUT]: Launcher 分派无窗口命令。DisplayApp 建立同一份 Workspace，退出时还原未确认的模式与临时调色。
 * [POS]: 应用入口。关闭主窗口后菜单栏保留，快捷键可以重新显示窗口。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@main
enum Launcher {
    @MainActor static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        if let flag = args.first, ["--cli", "--mcp", "--help", "get"].contains(flag) {
            exit(await DisplayCommand.run(args))
        }
        DisplayApp.main()
    }
}

struct DisplayApp: App {
    @NSApplicationDelegateAdaptor(DisplayDelegate.self) private var delegate
    @StateObject private var workspace = Workspace()

    var body: some Scene {
        Window("OpenBetterDisplay", id: "controls") {
            ControlWindow().environmentObject(workspace)
                .onAppear { delegate.workspace = workspace }
        }
        .defaultSize(width: 930, height: 710)
        .commands {
            CommandGroup(after: .appSettings) {
                Button("还原临时显示设置") { workspace.restore() }
                    .keyboardShortcut("0", modifiers: [.command, .option])
            }
        }
        MenuBarExtra("OpenBetterDisplay", systemImage: "display") {
            QuickMenu().environmentObject(workspace)
        }.menuBarExtraStyle(.window)
    }
}

@MainActor
final class DisplayDelegate: NSObject, NSApplicationDelegate {
    weak var workspace: Workspace?
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ notification: Notification) { workspace?.restore() }
}
