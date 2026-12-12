/**
 * [INPUT]: 合成桌面和隔离的菜单偏好。AppKit 在离屏状态创建下拉菜单。
 * [OUTPUT]: 验证按屏分组、隐藏、清空与色彩收藏的直接键和循环键。
 * [POS]: Interface 菜单回归。只检查菜单项，绝不发送输入源或色彩命令。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import XCTest
@testable import MacBento

final class DisplayChoiceTests: XCTestCase {
    private func display(_ id: UInt32, builtin: Bool = false) -> DisplayInfo {
        let mode = DisplayMode(width: 1280, height: 800, pixelWidth: 2560, pixelHeight: 1600, milliHz: 60_000)
        return DisplayInfo(id: id, uuid: "external-\(id)", name: "同名屏幕", builtIn: builtin, primary: false,
                           current: mode, modes: [mode])
    }

    @MainActor func testDeviceMenusHideUnconfiguredRowsAndNeverReuseAnotherDisplay() async throws {
        _ = NSApplication.shared
        let suite = "MacBento.Menu." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = display(2), second = display(3)
        let menu = DisplayChoices(workspace: Workspace(), defaults: defaults)
        let buttons = menu.row.arrangedSubviews.compactMap { $0 as? NSPopUpButton }
        XCTAssertEqual(buttons.count, 2)
        let profiles = try XCTUnwrap(buttons.first)
        let inputs = try XCTUnwrap(buttons.last)
        menu.update(first, profiles: true, inputs: true)
        XCTAssertTrue(menu.row.isHidden)

        defaults.set("/tmp/Work.icc", forKey: "color.favorite.EXTERNAL-2.3")
        let presets = InputPresetStore(uuid: first.uuid, defaults: defaults)
        let entries = [InputPreset(code: 15, name: "电脑", group: 2), InputPreset(code: 16, name: "隐藏", group: 0),
                       InputPreset(code: 17, name: "相机", group: 1)]
        try presets.save(InputPresets(uuid: first.uuid, enabled: true, entries: entries), replacing: presets.read())
        menu.update(first, profiles: true, inputs: true)
        XCTAssertFalse(menu.row.isHidden)
        XCTAssertEqual(profiles.itemTitles, ["试用色彩收藏", "3 · Work.icc"])
        XCTAssertEqual(inputs.numberOfItems, 4)
        XCTAssertEqual(inputs.item(at: 1)?.title, entries[2].title)
        XCTAssertTrue(inputs.item(at: 2)?.isSeparatorItem == true)
        XCTAssertEqual(inputs.item(at: 3)?.title, entries[0].title)
        menu.update(first, profiles: false, inputs: true)
        XCTAssertTrue(profiles.isHidden)
        XCTAssertTrue(profiles.itemArray.isEmpty)
        menu.update(first, profiles: true, inputs: false)
        XCTAssertTrue(inputs.isHidden)
        XCTAssertFalse(profiles.isHidden)
        menu.update(display(2, builtin: true), profiles: true, inputs: true)
        XCTAssertTrue(inputs.isHidden)
        menu.update(second, profiles: true, inputs: true)
        XCTAssertTrue(menu.row.isHidden)
        XCTAssertTrue(buttons.allSatisfy { $0.itemArray.isEmpty })
    }

    func testSevenColorKeysAreSeparateFromModes() {
        let actions = ShortcutAction.allCases.filter { $0.profileChoice != nil }
        XCTAssertEqual(actions.count, 7)
        XCTAssertEqual(Set(actions.map(\.title)).count, 7)
        XCTAssertEqual(ShortcutAction.previousProfile.profileChoice, .previous)
        XCTAssertEqual(ShortcutAction.nextProfile.profileChoice, .next)
        for slot in ProfileFavorites.slots {
            XCTAssertEqual(ShortcutAction(rawValue: "profile\(slot)")?.profileChoice, .slot(slot))
        }
        XCTAssertNil(ShortcutAction.previousFavorite.profileChoice)
        XCTAssertNil(ShortcutAction.nextFavorite.profileChoice)
    }
}
