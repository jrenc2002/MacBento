/**
 * [INPUT]: 离屏窗口挂载完整电池页，以独立偏好和内存回调模拟电源与窗口可见性。
 * [OUTPUT]: 验证提醒关闭时离屏挂载不订阅，可见时只订阅一次，隐藏后取消。
 * [POS]: Power 可见性回归。只检查订阅，不启动防休眠或请求通知权限。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import Combine
import SwiftUI
import XCTest
@testable import MacBento

final class BatteryVisibilityTests: XCTestCase {
    @MainActor func testHiddenBatteryPanelDoesNotListen() async throws {
        _ = NSApplication.shared
        let suite = "MacBento.BatteryVisibility." + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { prefs.removePersistentDomain(forName: suite) }
        var subscribed = 0, released = 0
        let io = BatteryAlertIO(read: { BatterySnapshot(sources: nil) }, observe: { _ in
            subscribed += 1
            return AnyCancellable { released += 1 }
        }, authorized: { _ in XCTFail(); return false }, post: { _, _ in XCTFail() })
        let alerts = BatteryAlerts(defaults: prefs, io: io)
        let power = IdlePower(acquire: { _ in XCTFail(); return nil }, release: { _ in XCTFail(); return false })
        let awake = AwakeSession(defaults: prefs, power: power, online: { [] })
        XCTAssertFalse(alerts.listening)
        let bounds = CGRect(x: 0, y: 0, width: 580, height: 660)
        let root = BatteryPanel(alerts: alerts, awake: awake).frame(width: bounds.width, height: bounds.height)
        let view = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = view
        view.frame = bounds
        view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertFalse(window.isVisible)
        XCTAssertFalse(alerts.listening, "不可见的电池页仍订阅电源事件")
        XCTAssertEqual(subscribed, 0)
        func observer(_ node: NSView) -> WindowVisibility.Observer? {
            if let source = node as? WindowVisibility.Observer { return source }
            for child in node.subviews {
                if let source = observer(child) { return source }
            }
            return nil
        }
        let source = try XCTUnwrap(observer(view))
        source.change?(true)
        source.change?(true)
        XCTAssertTrue(alerts.listening)
        XCTAssertEqual(subscribed, 1)
        source.change?(false)
        XCTAssertFalse(alerts.listening)
        XCTAssertEqual(released, 1)
    }
}
