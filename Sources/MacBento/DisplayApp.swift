/**
 * [INPUT]: 命令行参数区分全局设置、单屏命令与图形界面。AppKit 发送应用、窗口和菜单事件。
 * [OUTPUT]: Launcher 分派无窗口命令。DisplayDelegate 按需挂载 SwiftUI，提供采集时可临时收起的窗口。
 * [POS]: 只有 Workspace 和状态栏图标常驻，后台快捷键与虚拟屏不依赖主窗口。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@main
enum Launcher {
    @MainActor static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        if let flag = args.first, ["--cli", "--mcp", "--help", "get", "set", "toggle", "help"].contains(flag) {
            exit(await DisplayCommand.run(args))
        }
        launch()
    }

    @MainActor private static func launch() {
        let app = NSApplication.shared
        let delegate = DisplayDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class DisplayDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private lazy var workspace = Workspace()
    private var status: StatusMenu?
    private var window: NSWindow?
    private let menuOnly = UserDefaults.standard.bool(forKey: "MenuBarOnly")

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(menuOnly ? .accessory : .regular)
        installCommands()
        workspace.openWindow = { [weak self] in self?.showWindow() }
        status = StatusMenu(workspace: workspace)
        workspace.closePopover = { [weak self] in self?.status?.close() }
        workspace.start()
        if !menuOnly { showWindow() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows visible: Bool) -> Bool {
        showWindow()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ notification: Notification) { workspace.restore() }

    // MARK: - 窗口关闭时清理托管视图，保留当前设备和页面选择。
    @objc private func showWindow() {
        status?.close()
        if window == nil {
            let controller = NSHostingController(rootView: ControlWindow().environmentObject(workspace))
            let panel = NSWindow(contentViewController: controller)
            panel.isReleasedWhenClosed = false
            panel.title = "MacBento"
            panel.styleMask = [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView]
            panel.toolbarStyle = .unified
            panel.setContentSize(NSSize(width: 930, height: 710))
            panel.center()
            panel.setFrameAutosaveName("controls")
            CaptureController.controlWindow = panel
            panel.delegate = self
            window = panel
        }
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow, closing === window else { return }
        closing.delegate = nil
        window = nil
    }

    @objc private func restore() { workspace.restore() }
    @objc private func refresh() { workspace.refresh() }

    // MARK: - 使用系统响应链，让文字编辑和窗口命令始终作用于前台控件。
    private func installCommands() {
        let main = NSMenu()
        func menu(_ title: String) -> NSMenu {
            let child = NSMenu(title: title)
            let item = NSMenuItem()
            main.addItem(item)
            item.submenu = child
            return child
        }
        let app = menu("MacBento")
        app.addItem(withTitle: "关于 MacBento", action: #selector(NSApp.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "打开控制窗口", action: #selector(showWindow), keyEquivalent: ",").target = self
        let reset = app.addItem(withTitle: "还原临时显示设置", action: #selector(restore), keyEquivalent: "0")
        reset.target = self
        reset.keyEquivalentModifierMask = [.command, .option]
        app.addItem(.separator())
        app.addItem(withTitle: "隐藏 MacBento", action: #selector(NSApp.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "退出 MacBento", action: #selector(NSApp.terminate(_:)), keyEquivalent: "q")

        let edit = menu("编辑")
        edit.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let windows = menu("窗口")
        windows.addItem(withTitle: "刷新显示器", action: #selector(refresh), keyEquivalent: "r").target = self
        windows.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windows.addItem(withTitle: "关闭", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.windowsMenu = windows
        NSApp.mainMenu = main
    }
}
