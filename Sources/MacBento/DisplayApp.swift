/**
 * [INPUT]: 命令行参数区分全局设置、单屏命令与图形界面。AppKit 发送应用、窗口、菜单、屏幕变更和系统唤醒事件。
 * [OUTPUT]: Launcher 分派普通命令和 JSON 请求，非法输入也保留无窗口路径。DisplayDelegate 独立恢复防休眠规则、已启用的拖动分屏、电视联动、电量提醒和失联内建屏。按需创建合盖控制器、工作区和主窗口。快捷指令读取试用状态。退出时先还原合盖断开的内建屏，再等待本进程录屏封装，撤回传输色彩和 XDR 试用，再恢复调色。
 * [POS]: 桌面变更与系统唤醒只订阅一次。工作区接管原有控制器和恢复记录。注册快捷键前先安装主菜单。退出时释放已开启的顶排媒体键。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI
import Combine

@main
enum Launcher {
    @MainActor static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        if let flag = args.first, ["--cli", "--mcp", "--help", "json", "-json", "--json", "get", "set", "toggle", "help"].contains(flag) {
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
    private lazy var lidMode = LidModeController()
    private var screenChanges = Set<AnyCancellable>()
    private var activeWorkspace: Workspace?
    var hasDisplayPreview: Bool { activeWorkspace?.lidMode.isPreviewing() ?? false }
    private var workspace: Workspace {
        if let activeWorkspace { return activeWorkspace }
        installCommands()
        observeScreens()
        let model = Workspace(lidMode: lidMode)
        activeWorkspace = model
        model.openWindow = { [weak self] in self?.showWindow() }
        model.closePopover = { [weak self] in self?.status?.close() }
        model.start()
        return model
    }
    private var status: StatusMenu?
    private var window: NSWindow?
    private let menuOnly = UserDefaults.standard.bool(forKey: "MenuBarOnly")

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(menuOnly ? .accessory : .regular)
        status = StatusMenu { [unowned self] in self.workspace }
        AwakeSession.resumeIfNeeded()
        BatteryAlerts.resumeIfNeeded()
        CECPowerSession.resumeIfNeeded()
        WindowSnapSession.resumeIfNeeded()
        if let awake = AwakeSession.current, !awake.displays.isEmpty { observeScreens() }
        if Workspace.needsLaunch(menuOnly: menuOnly, defaults: .standard) {
            _ = workspace
        } else if LidModeController.needsLaunch(in: .standard) {
            observeScreens()
            lidMode.start()
        }
        lidMode.recoverOrphanedIfNeeded()
        if !menuOnly { showWindow() }
    }

    // 订阅跨越首次打开工具的时刻。按通知送达时的状态选目标，避免重复采样。
    private func observeScreens() {
        guard screenChanges.isEmpty else { return }
        let handleChange: () -> Void = { [weak self] in
            guard let self else { return }
            if let awake = AwakeSession.current, !awake.displays.isEmpty { awake.refresh() }
            if let activeWorkspace { activeWorkspace.refresh() }
            else { lidMode.screensChanged() }
        }
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .debounce(for: .milliseconds(250), scheduler: RunLoop.main)
            .sink { _ in handleChange() }
            .store(in: &screenChanges)
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        workspaceCenter.publisher(for: NSWorkspace.didWakeNotification)
            .merge(with: workspaceCenter.publisher(for: NSWorkspace.screensDidWakeNotification))
            .debounce(for: .milliseconds(350), scheduler: RunLoop.main)
            .sink { _ in handleChange() }
            .store(in: &screenChanges)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows visible: Bool) -> Bool {
        showWindow()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        CaptureController.prepareForTermination(sender)
    }

    func applicationWillTerminate(_ notification: Notification) {
        lidMode.restoreBeforeExit()
        SignalTrial.stopIfNeeded()
        XDRTrial.stopIfNeeded()
        AwakeSession.current?.shutdown()
        if activeWorkspace != nil { MediaKeys.shared.shutdown() }
        BatteryAlerts.current?.shutdown()
        CECPowerSession.current?.shutdown()
        WindowSnapSession.current?.shutdown()
        if let activeWorkspace { activeWorkspace.restore() }
        else { ColorController.current?.restoreAll() }
    }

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
