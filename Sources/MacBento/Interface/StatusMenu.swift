/**
 * [INPUT]: NSStatusItem 区分左右键和 Control 点击。MenuIcon 和防休眠状态决定系统图标。用户操作时才取得工作区。
 * [OUTPUT]: StatusMenu 左键按需创建 QuickMenu，双窗菜单展开时锁定两款应用。右键按需读取分屏预设与电量，分发分屏、截录屏、图片置顶、文本和二维码动作。
 * [POS]: 菜单栏的 AppKit 边界。关闭弹窗即释放控制器。只按 UUID 记住本次手动选择的屏幕。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit

@MainActor
final class StatusMenu: NSObject, NSPopoverDelegate, NSMenuDelegate {
    private struct PairChoice {
        let action: WindowPairAction
        let apps: WindowAppPair
    }

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let loadWorkspace: () -> Workspace
    private var workspace: Workspace { loadWorkspace() }
    private var popover: NSPopover?
    private var preferred: String?

    init(workspace: @escaping () -> Workspace) {
        loadWorkspace = workspace
        super.init()
        guard let button = item.button else { return }
        NotificationCenter.default.addObserver(self, selector: #selector(refreshIcon), name: MenuIcon.changed, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshIcon), name: AwakeSession.changed, object: nil)
        refreshIcon()
        button.target = self
        button.action = #selector(toggle)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    @objc private func refreshIcon() {
        let icon = UserDefaults.standard.string(forKey: MenuIcon.key).flatMap(MenuIcon.init(rawValue:)) ?? .grid
        let awake = AwakeSession.current?.active
        let image = awake == nil ? icon.rawValue : "cup.and.saucer.fill"
        item.button?.image = NSImage(systemSymbolName: image, accessibilityDescription: "MacBento")
        item.button?.toolTip = awake.map { "MacBento · " + $0.rawValue + "防休眠中" } ?? "MacBento · 右键显示快捷操作"
    }

    @objc private func toggle() {
        guard let button = item.button else { return }
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            close()
            let menu = NSMenu()
            menu.addItem(withTitle: "所有工具", action: #selector(tools), keyEquivalent: "").target = self
            let split = menu.addItem(withTitle: "快速分屏", action: nil, keyEquivalent: "")
            let submenu = NSMenu(title: split.title)
            if let presets = try? WindowPresetStore().read(), !presets.isEmpty {
                submenu.addItem(.sectionHeader(title: "我的分屏预设"))
                for preset in presets {
                    let item = submenu.addItem(withTitle: preset.name, action: #selector(runAction(_:)), keyEquivalent: "")
                    item.representedObject = preset
                    item.toolTip = preset.summary
                    item.target = self
                }
            }
            for group in WindowTile.groups {
                if !submenu.items.isEmpty { submenu.addItem(.separator()) }
                for tile in group.tiles {
                    let item = submenu.addItem(withTitle: tile.title, action: #selector(runAction(_:)), keyEquivalent: "")
                    item.representedObject = tile.rawValue
                    item.target = self
                }
            }
            submenu.addItem(.separator())
            let pairs = NSMenu(title: "双窗分屏")
            pairs.delegate = self
            pairs.addItem(.sectionHeader(title: WindowPairAction.hint))
            submenu.addItem(withTitle: pairs.title, action: nil, keyEquivalent: "").submenu = pairs
            submenu.addItem(withTitle: "分屏设置…", action: #selector(tiling), keyEquivalent: "").target = self
            split.submenu = submenu
            menu.addItem(withTitle: "快速启动", action: #selector(launcher), keyEquivalent: "").target = self
            menu.addItem(withTitle: "屏幕取色", action: #selector(pixel), keyEquivalent: "").target = self
            menu.addItem(withTitle: "图片转文字", action: #selector(textScan), keyEquivalent: "").target = self
            menu.addItem(withTitle: "纯文本工具", action: #selector(plainText), keyEquivalent: "").target = self
            menu.addItem(withTitle: "二维码", action: #selector(qrCode), keyEquivalent: "").target = self
            let capture = menu.addItem(withTitle: "截屏与录屏", action: nil, keyEquivalent: "")
            let captureMenu = NSMenu(title: capture.title)
            for action in CaptureAction.allCases {
                let item = captureMenu.addItem(withTitle: action.title, action: #selector(runAction(_:)), keyEquivalent: "")
                item.representedObject = action.rawValue
                item.target = self
            }
            captureMenu.addItem(.separator())
            let pins = PinnedCaptures.shared
            if pins.hasRecent && pins.canPin {
                captureMenu.addItem(withTitle: "置顶最近截图", action: #selector(pinRecent), keyEquivalent: "").target = self
            }
            if pins.canPin {
                captureMenu.addItem(withTitle: "置顶本地图片…", action: #selector(pinLocal), keyEquivalent: "").target = self
            }
            if pins.hasPins {
                captureMenu.addItem(withTitle: "关闭全部置顶图片", action: #selector(closePins), keyEquivalent: "").target = self
            }
            captureMenu.addItem(.separator())
            captureMenu.addItem(withTitle: "截屏与录屏设置…", action: #selector(captures), keyEquivalent: "").target = self
            capture.submenu = captureMenu
            let battery = BatterySnapshot.current.menuTitle ?? "电源状态"
            menu.addItem(withTitle: battery, action: #selector(power), keyEquivalent: "").target = self
            menu.addItem(AwakeSession.shared.menuItem())
            menu.addItem(withTitle: "活动监控", action: #selector(activity), keyEquivalent: "").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "排列与镜像", action: #selector(arrange), keyEquivalent: "").target = self
            menu.addItem(withTitle: "虚拟显示器", action: #selector(virtual), keyEquivalent: "").target = self
            menu.addItem(withTitle: "画中画与串流", action: #selector(stream), keyEquivalent: "").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "自定菜单栏…", action: #selector(customize), keyEquivalent: "").target = self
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

    // MARK: - 展开双窗子菜单才启动前台应用通知。此处不读取窗口。
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let tiler = WindowTiler.shared
        tiler.start()
        if let apps = tiler.appPair {
            let names = apps.names
            menu.addItem(.sectionHeader(title: "\(names.first) · \(names.second)"))
            for action in WindowPairAction.allCases {
                let item = menu.addItem(withTitle: action.title, action: #selector(runAction(_:)), keyEquivalent: "")
                item.representedObject = PairChoice(action: action, apps: apps)
                item.target = self
            }
        } else {
            menu.addItem(.sectionHeader(title: WindowPairAction.hint))
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "分屏设置…", action: #selector(tiling), keyEquivalent: "").target = self
    }

    @objc private func runAction(_ sender: NSMenuItem) {
        if let choice = sender.representedObject as? PairChoice {
            if WindowAccess.trusted {
                WindowTiler.shared.applyPair(choice.action, expected: choice.apps, feedback: true)
            } else { workspace.show(.tiling) }
            return
        }
        if let preset = sender.representedObject as? WindowPreset {
            // 菜单栏独立启动时，首次分屏也要先识别前台应用。
            let model = workspace
            if WindowAccess.trusted { WindowTiler.shared.apply(preset, feedback: true) }
            else { model.show(.tiling) }
            return
        }
        guard let key = sender.representedObject as? String, let action = ShortcutAction(rawValue: key) else { return }
        workspace.perform(action)
    }
    @objc private func customize() { workspace.show(.shortcuts) }
    @objc private func tools() { workspace.show(.tools) }
    @objc private func tiling() { workspace.show(.tiling) }
    @objc private func launcher() { workspace.show(.launcher) }
    @objc private func pixel() { workspace.show(.pixel) }
    @objc private func textScan() { workspace.show(.textScan) }
    @objc private func plainText() { workspace.show(.plainText) }
    @objc private func qrCode() { workspace.show(.qrCode) }
    @objc private func pinRecent() { PinnedCaptures.shared.pinRecent() }
    @objc private func pinLocal() { PinnedCaptures.shared.chooseImage() }
    @objc private func closePins() { PinnedCaptures.shared.closeAll() }
    @objc private func captures() { workspace.show(.capture) }
    @objc private func power() { workspace.show(.battery) }
    @objc private func activity() { workspace.show(.activity) }
    @objc private func arrange() { workspace.show(.layout) }
    @objc private func virtual() { workspace.show(.virtual) }
    @objc private func stream() { workspace.show(.stream) }
    @objc private func restore() { workspace.restore() }
}
