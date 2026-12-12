/**
 * [INPUT]: QuickMenu 指定当前屏幕和可见项。ProfileFavorites 与 InputPresetStore 提供该屏幕的本地记录。
 * [OUTPUT]: DisplayChoices 生成两个按需出现的原生菜单。选项绑定原设备和用户看到的文件或输入源。
 * [POS]: 打开菜单不探测设备。颜色交给工作区试用，输入源确认后才交给硬件队列。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit

@MainActor
final class DisplayChoices {
    private enum Selection {
        case profile(Int, URL)
        case input(InputPresets, InputPreset)
    }

    private let workspace: Workspace
    private let defaults: UserDefaults
    private let profiles = NSPopUpButton(frame: .zero, pullsDown: true)
    private let inputs = NSPopUpButton(frame: .zero, pullsDown: true)
    let row: NSStackView

    init(workspace: Workspace, defaults: UserDefaults = .standard) {
        self.workspace = workspace
        self.defaults = defaults
        row = MenuControls.row(profiles, inputs)
        row.distribution = .fillEqually
        profiles.setAccessibilityLabel("试用色彩收藏")
        inputs.setAccessibilityLabel("切换输入源")
    }

    func update(_ screen: DisplayInfo, profiles showProfiles: Bool, inputs showInputs: Bool) {
        profiles.removeAllItems()
        inputs.removeAllItems()
        if showProfiles {
            let saved = ProfileFavorites(displayUUID: screen.uuid, defaults: defaults).urls()
            if !saved.isEmpty {
                profiles.addItem(withTitle: "试用色彩收藏")
                for slot in ProfileFavorites.slots {
                    guard let file = saved[slot] else { continue }
                    add("\(slot) · \(file.lastPathComponent)", symbol: "paintpalette",
                        to: profiles, on: screen, choice: .profile(slot, file))
                }
            }
        }
        if showInputs, !screen.builtIn,
           let settings = try? InputPresetStore(uuid: screen.uuid, defaults: defaults).read() {
            let visible = settings.visible
            if !visible.isEmpty {
                inputs.addItem(withTitle: "切换输入源…")
                var group = visible.first?.group
                for item in visible {
                    if item.group != group { inputs.menu?.addItem(.separator()) }
                    group = item.group
                    add(item.title, symbol: item.symbol, to: inputs, on: screen, choice: .input(settings, item))
                }
            }
        }
        profiles.isHidden = profiles.numberOfItems < 2
        inputs.isHidden = inputs.numberOfItems < 2
        row.isHidden = profiles.isHidden && inputs.isHidden
    }

    private func add(_ title: String, symbol: String, to button: NSPopUpButton,
                     on screen: DisplayInfo, choice: Selection) {
        let item = NSMenuItem(title: title, action: #selector(choose(_:)), keyEquivalent: "")
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        item.target = self
        item.representedObject = (screen, choice)
        button.menu?.addItem(item)
    }

    @objc private func choose(_ sender: NSMenuItem) {
        guard let (screen, choice) = sender.representedObject as? (DisplayInfo, Selection) else { return }
        workspace.closePopover?()
        Task { [workspace] in
            do {
                switch choice {
                case let .profile(slot, file):
                    guard ProfileFavorites(displayUUID: screen.uuid).urls()[slot] == file else {
                        throw ProfileQuickChoice.Issue.changed
                    }
                    try await workspace.previewProfile(.slot(slot), on: screen)
                case let .input(settings, item):
                    guard !workspace.previewingSettings else { throw ProfileQuickChoice.Issue.busy }
                    let alert = NSAlert()
                    alert.messageText = "切换「\(screen.name)」到「\(item.title)」？"
                    alert.informativeText = "这台 Mac 的画面会从该屏幕消失。请用显示器按键切回。"
                    alert.addButton(withTitle: "取消")
                    alert.addButton(withTitle: "切换")
                    guard alert.runModal() == .alertSecondButtonReturn else { return }
                    guard !workspace.previewingSettings else { throw ProfileQuickChoice.Issue.busy }
                    try await settings.select(item, on: screen)
                }
            } catch {
                let alert = NSAlert()
                alert.messageText = "无法完成显示调整 · 「\(screen.name)」"
                alert.informativeText = error.localizedDescription
                alert.runModal()
            }
        }
    }
}
