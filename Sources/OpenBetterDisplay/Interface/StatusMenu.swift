/**
 * [INPUT]: NSStatusItem 区分左键、右键和按住 Control 的点击。
 * [OUTPUT]: StatusMenu 左键按需创建 QuickMenu，右键显示原生操作菜单。
 * [POS]: 菜单栏的 AppKit 边界。关闭弹窗即释放 SwiftUI 视图，状态留给 Workspace。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
final class StatusMenu: NSObject, NSPopoverDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let workspace: Workspace
    private var popover: NSPopover?

    init(workspace: Workspace) {
        self.workspace = workspace
        super.init()
        guard let button = item.button else { return }
        button.image = NSImage(systemSymbolName: "display", accessibilityDescription: "OpenBetterDisplay")
        button.toolTip = "OpenBetterDisplay · 右键显示快捷操作"
        button.target = self
        button.action = #selector(toggle)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    @objc private func toggle() {
        guard let button = item.button else { return }
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            close()
            let menu = NSMenu()
            menu.addItem(withTitle: "打开控制窗口", action: #selector(openControls), keyEquivalent: "").target = self
            menu.addItem(withTitle: "排列与镜像", action: #selector(arrange), keyEquivalent: "").target = self
            menu.addItem(withTitle: "虚拟显示器", action: #selector(virtual), keyEquivalent: "").target = self
            menu.addItem(withTitle: "画中画与串流", action: #selector(stream), keyEquivalent: "").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "还原临时显示设置", action: #selector(restore), keyEquivalent: "").target = self
            menu.addItem(withTitle: "退出", action: #selector(NSApp.terminate(_:)), keyEquivalent: "q")
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.minY), in: button)
            return
        }
        if popover != nil { close(); return }
        let panel = NSPopover()
        panel.behavior = .transient
        panel.animates = false
        panel.delegate = self
        let content = NSHostingController(rootView: QuickMenu().environmentObject(workspace))
        content.sizingOptions = [.preferredContentSize]
        panel.contentViewController = content
        panel.contentSize = content.view.fittingSize
        popover = panel
        panel.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        panel.contentViewController?.view.window?.makeKey()
    }

    func close() { popover?.performClose(nil) }
    func popoverDidClose(_ notification: Notification) {
        if notification.object as? NSPopover === popover { popover = nil }
    }

    @objc private func openControls() { workspace.openWindow?() }
    @objc private func arrange() { workspace.page = .layout; openControls() }
    @objc private func virtual() { workspace.page = .virtual; openControls() }
    @objc private func stream() { workspace.page = .stream; openControls() }
    @objc private func restore() { workspace.restore() }
}
