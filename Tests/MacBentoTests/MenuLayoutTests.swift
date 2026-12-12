/**
 * [INPUT]: 隔离的偏好域、合成桌面和计数闭包。AppKit 在离屏窗口中布局。
 * [OUTPUT]: 验证默认值、展开与隐藏、模式恢复和设备调用次数。
 * [POS]: 菜单条目的回归边界。无需真实电量、音响或背光读数。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import XCTest
@testable import MacBento

final class MenuLayoutTests: XCTestCase {
    func testRowsPersistOnlyOverridesAndIgnoreInvalidValues() throws {
        let suite = "MacBento.MenuTests." + UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        var layout = MenuLayout.load(from: store)
        XCTAssertTrue(QuickItem.allCases.allSatisfy { layout.shows($0, expanded: false) })
        XCTAssertFalse(layout.hasMore)
        layout[.hardware] = .expanded
        layout[.volume] = .hidden
        layout.save(to: store)
        XCTAssertTrue(layout.hasMore)
        XCTAssertEqual(MenuLayout.load(from: store), layout)
        XCTAssertEqual(store.dictionary(forKey: "menu.rows")?.count, 2)
        XCTAssertFalse(layout.shows(.hardware, expanded: false))
        XCTAssertTrue(layout.shows(.hardware, expanded: true))
        XCTAssertFalse(layout.shows(.volume, expanded: true))
        store.set(["width": "expanded", "volume": 4, "rate": "hidden", "scale": "legacy"], forKey: "menu.rows")
        let loaded = MenuLayout.load(from: store)
        XCTAssertFalse(loaded.hasMore)
        XCTAssertEqual(loaded[.rate], .hidden)
        XCTAssertEqual(loaded[.volume], .always)
        XCTAssertEqual(loaded[.scale], .always)
        MenuLayout().save(to: store)
        XCTAssertNil(store.object(forKey: "menu.rows"))
    }

    @MainActor private func model() -> Workspace {
        _ = NSApplication.shared
        let workspace = Workspace()
        let mode = DisplayMode(width: 1440, height: 900, pixelWidth: 2880, pixelHeight: 1800, milliHz: 60_000)
        workspace.screens = [DisplayInfo(id: .max - 4, uuid: "menu-fixture", name: "工作屏", builtIn: false,
                                         primary: true, current: mode, modes: [mode])]
        return workspace
    }

    @MainActor private func buttons(_ menu: QuickMenu) -> [NSButton] {
        menu.view.subviews.flatMap(\.subviews).compactMap { $0 as? NSButton }.filter { !$0.isHiddenOrHasHiddenAncestor }
    }

    @MainActor func testHiddenMenuKeepsRecoveryControlsAndSkipsHardware() async throws {
        let workspace = model()
        var layout = MenuLayout()
        for item in QuickItem.allCases { layout[item] = .hidden }
        let menu = QuickMenu(workspace: workspace, preferred: nil, layout: layout,
                             readings: MenuReadings(battery: { XCTFail(); return nil },
                                                    backlight: { _ in XCTFail(); return BacklightSample(level: 0) },
                                                    audio: { _ in XCTFail() }))
        _ = menu.view
        menu.viewWillAppear()
        let titles = buttons(menu).map(\.title)
        for label in ["所有工具", "打开控制窗口", "恢复调光", "退出", "工作屏"] {
            XCTAssertTrue(titles.contains(label), label)
        }
        XCTAssertFalse(buttons(menu).contains(where: { $0.toolTip == "展开菜单" }))
        workspace.backlightChanges.send(try XCTUnwrap(workspace.screens.first).id)
        workspace.trial.error = "未切换"
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(buttons(menu).contains { $0.title == "关闭" })
        menu.viewDidDisappear()
    }

    @MainActor func testOpeningAndClosingExpandedRowsLimitsReads() async throws {
        var layout = MenuLayout()
        for item in QuickItem.allCases { layout[item] = .expanded }
        var batteryReads = 0, backlightReads = 0
        var sound: [Bool] = []
        let readings = MenuReadings(battery: { batteryReads += 1; return "示例电池" }, backlight: { _ in
            backlightReads += 1
            return BacklightSample(level: 0.6)
        }, audio: { sound.append($0) })
        let workspace = model()
        let menu = QuickMenu(workspace: workspace, preferred: nil, layout: layout, readings: readings)
        _ = menu.view
        menu.viewWillAppear()
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: menu.preferredContentSize),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = menu.view
        defer { window.close() }
        menu.onSizeChange = { window.setContentSize($0) }
        let height = menu.preferredContentSize.height
        XCTAssertTrue(sound.isEmpty)
        XCTAssertEqual(batteryReads, 0)
        let toggle = try XCTUnwrap(buttons(menu).first { $0.toolTip == "展开菜单" })
        toggle.performClick(nil)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(batteryReads, 1)
        XCTAssertEqual(backlightReads, 1)
        XCTAssertEqual(sound, [true])
        XCTAssertGreaterThan(menu.preferredContentSize.height, height + 80)
        XCTAssertTrue(buttons(menu).contains { $0.title == "示例电池" })
        toggle.performClick(nil)
        workspace.backlightChanges.send(try XCTUnwrap(workspace.screens.first).id)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(batteryReads, 1)
        XCTAssertEqual(backlightReads, 1)
        XCTAssertEqual(sound, [true, false])
        XCTAssertEqual(menu.preferredContentSize.height, height, accuracy: 1)
        XCTAssertEqual(window.frame.height, height, accuracy: 1)
        XCTAssertFalse(window.isVisible)
        toggle.performClick(nil)
        menu.viewDidDisappear()
        await Task.yield()
        XCTAssertEqual(sound, [true, false, true, false])
        XCTAssertEqual(backlightReads, 1)
    }

    @MainActor func testIconChoicesAreAvailable() async {
        for item in MenuIcon.allCases {
            XCTAssertNotNil(NSImage(systemSymbolName: item.rawValue, accessibilityDescription: item.title))
        }
    }
}
