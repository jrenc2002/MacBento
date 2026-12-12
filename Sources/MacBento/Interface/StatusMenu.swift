/**
 * [INPUT]: NSStatusItem 区分左右键和 Control 点击。打开弹窗前核对屏盖状态。
 * [OUTPUT]: StatusMenu 左键按需创建 QuickMenu，右键提供所有工具与常用操作。
 * [POS]: 菜单栏的 AppKit 边界。关闭弹窗即释放控制器。只按 UUID 记住本次手动选择的屏幕。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit

@MainActor
final class StatusMenu: NSObject, NSPopoverDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let workspace: Workspace
    private var popover: NSPopover?
    private var preferred: String?

    init(workspace: Workspace) {
        self.workspace = workspace
        super.init()
        guard let button = item.button else { return }
        button.image = NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: "MacBento")
        button.toolTip = "MacBento · 右键显示快捷操作"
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
            menu.addItem(withTitle: "所有工具", action: #selector(tools), keyEquivalent: "").target = self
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
        workspace.refreshPanel()
        let panel = NSPopover()
        panel.behavior = .transient
        panel.animates = false
        panel.delegate = self
        let content = QuickMenu(workspace: workspace, preferred: preferred)
        content.onSelection = { [weak self] in self?.preferred = $0 }
        content.onTopologyChange = { [weak self] in self?.close() }
        panel.contentViewController = content
        _ = content.view
        panel.contentSize = content.preferredContentSize
        content.onSizeChange = { [weak panel] in panel?.contentSize = $0 }
        popover = panel
        panel.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        panel.contentViewController?.view.window?.makeKey()
    }

    func close() { popover?.performClose(nil) }
    func popoverDidClose(_ notification: Notification) {
        if notification.object as? NSPopover === popover { popover = nil }
    }

    @objc private func openControls() { workspace.openWindow?() }
    @objc private func tools() { workspace.page = .tools; openControls() }
    @objc private func arrange() { workspace.page = .layout; openControls() }
    @objc private func virtual() { workspace.page = .virtual; openControls() }
    @objc private func stream() { workspace.page = .stream; openControls() }
    @objc private func restore() { workspace.restore() }
}
