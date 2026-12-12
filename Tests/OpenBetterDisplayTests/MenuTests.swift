/**
 * [INPUT]: 使用 AppKit 离屏排列菜单控件，不触发硬件写入或系统设置。
 * [OUTPUT]: 验证设备断开关闭菜单、缩放行两端对齐及亮度读数缺失时的禁用状态。
 * [POS]: 只检查 Interface 的菜单布局，不要求可见窗口和辅助功能授权。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import XCTest
@testable import OpenBetterDisplay

final class MenuTests: XCTestCase {
    @MainActor func testDisconnectClosesMenuInsteadOfRetargeting() async {
        _ = NSApplication.shared
        let model = Workspace()
        let mode = DisplayMode(width: 1024, height: 768, pixelWidth: 2048, pixelHeight: 1536, milliHz: 60_000)
        func monitor(_ id: UInt32, builtIn: Bool) -> DisplayInfo {
            DisplayInfo(id: id, uuid: "test-\(id)", name: "Test", builtIn: builtIn,
                        primary: !builtIn, current: mode, modes: [mode])
        }
        let external = monitor(.max - 1, builtIn: false)
        let laptop = monitor(.max - 2, builtIn: true)
        model.screens = [external, laptop]
        let menu = QuickMenu(workspace: model, preferred: laptop.uuid)
        let closed = expectation(description: "关掉失去目标的菜单")
        menu.onTopologyChange = { closed.fulfill() }
        _ = menu.view
        let devices = menu.view.subviews.flatMap(\.subviews).compactMap { $0 as? NSPopUpButton }
        XCTAssertTrue(devices.contains { $0.selectedItem?.representedObject as? String == laptop.uuid })
        model.screens = [external]
        await fulfillment(of: [closed], timeout: 1)
        withExtendedLifetime(menu) {}
    }

    @MainActor func testRowSpansMenuAndPinsTrailingControl() async {
        _ = NSApplication.shared
        let left = MenuControls.label("文字更大", small: true)
        let size = MenuControls.label("1920 × 1080", small: true)
        size.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let right = MenuControls.label("空间更多", small: true)
        let row = MenuControls.row(left, size, right)
        row.setFrameSize(row.fittingSize)
        row.layoutSubtreeIfNeeded()
        // 原生标签在排版边界外保留文字绘制空间。
        XCTAssertEqual(right.alignmentRect(forFrame: right.frame).maxX, MenuControls.width, accuracy: 1)
        XCTAssertEqual(size.alignmentRect(forFrame: size.frame).midX, MenuControls.width / 2, accuracy: 4)
    }

    @MainActor func testMissingBacklightNeverEnablesAnInventedValue() async {
        _ = NSApplication.shared
        let control = MenuLevel("硬件亮度")
        control.display(nil)
        XCTAssertFalse(control.slider.isEnabled)
        XCTAssertTrue(control.slider.isHidden)
        control.display(0.64, writable: false)
        XCTAssertFalse(control.slider.isEnabled)
        XCTAssertEqual(control.slider.doubleValue, 0.64, accuracy: 0.001)
        control.display(0.3)
        XCTAssertTrue(control.slider.isEnabled)
        XCTAssertFalse(control.slider.isHidden)
    }
}
