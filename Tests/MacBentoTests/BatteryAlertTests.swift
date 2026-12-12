/**
 * [INPUT]: 合成电源描述、独立偏好域以及可撤销的模拟电源订阅、通知权限与投递结果。
 * [OUTPUT]: 验证两行阈值控件高度、页面与提醒共用事件源，越线方向、初读、重启、抖动、缺测、拒绝与过期投递。
 * [POS]: Power 离线测试。不会注册 IOPS、请求通知权限、发送系统通知或更改真实供电状态。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Combine
import SwiftUI
import IOKit.ps
import XCTest
@testable import MacBento

final class BatteryAlertTests: XCTestCase {
    @MainActor private final class Probe {
        let suite = "MacBento.BatteryAlert." + UUID().uuidString
        lazy var defaults = UserDefaults(suiteName: suite)!
        var snapshot = BatterySnapshot(sources: nil)
        var reads = 0
        var subscriptions = 0
        var releases = 0
        var change: (() -> Void)?
        var available = true
        var allow = true
        var refusePost = false
        var requests = [Bool]()
        var posted = [BatteryAlert]()
        var percentages = [Int]()

        func session() -> BatteryAlerts {
            let io = BatteryAlertIO(read: { [self] in
                reads += 1
                return snapshot
            }, observe: { [self] callback in
                guard available else { return nil }
                subscriptions += 1
                change = callback
                return AnyCancellable { [self] in
                    releases += 1
                    change = nil
                }
            }, authorized: { [self] request in
                requests.append(request)
                return allow
            }, post: { [self] kind, value in
                posted.append(kind)
                percentages.append(value)
                if refusePost { throw CocoaError(.fileWriteUnknown) }
            })
            return BatteryAlerts(defaults: defaults, io: io)
        }

        func emit(_ percent: Int, plugged: Bool = false, full: Bool = false) {
            snapshot = BatterySnapshot(sources: [[
                kIOPSTypeKey: kIOPSInternalBatteryType, kIOPSCurrentCapacityKey: percent, kIOPSMaxCapacityKey: 100,
                kIOPSPowerSourceStateKey: plugged ? kIOPSACPowerValue : kIOPSBatteryPowerValue,
                kIOPSIsChargingKey: plugged && !full, kIOPSIsChargedKey: full
            ]])
            change?()
        }

        func clean() { defaults.removePersistentDomain(forName: suite) }
    }

    @MainActor func testThresholdSteppersFitTwoCompactRows() async throws {
        _ = NSApplication.shared
        let box = CGRect(x: 0, y: 0, width: 540, height: 360)
        let probe = Probe()
        defer { probe.clean() }
        let alerts = probe.session()
        let root = Form { BatteryAlertControls(alerts: alerts) }
            .formStyle(.grouped).frame(width: box.width, height: box.height)
        let view = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: box, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = view
        view.frame = box
        view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(200))
        view.layoutSubtreeIfNeeded()
        func rows(_ child: NSView) -> [CGFloat] {
            if child is NSStepper { return [view.convert(child.bounds, from: child).midY] }
            return child.subviews.flatMap(rows)
        }
        let positions = rows(view)
        XCTAssertEqual(positions.count, 2)
        if positions.count == 2 {
            XCTAssertLessThan(abs(positions[1] - positions[0]), 72, "标题被挤压后逐字换行")
        }
        XCTAssertFalse(window.isVisible)
    }

    @MainActor func testOffByDefaultAndOneSubscriptionForPanelAndBothReminders() async {
        let p = Probe()
        defer { p.clean() }
        let model = p.session()
        XCTAssertFalse(BatteryAlerts.needsLaunch(in: p.defaults))
        XCTAssertEqual(model.threshold(.low), 20)
        XCTAssertEqual(model.threshold(.high), 80)
        model.refresh()
        XCTAssertEqual(p.reads, 0)
        XCTAssertEqual(p.subscriptions, 0)
        model.setVisible(true)
        XCTAssertTrue(p.requests.isEmpty)
        p.emit(44)
        XCTAssertEqual(p.reads, 2)
        XCTAssertEqual(model.reading.percent, 44)
        await model.setEnabled(true, for: .low)
        await model.setEnabled(true, for: .high)
        model.setVisible(false)
        XCTAssertTrue(BatteryAlerts.needsLaunch(in: p.defaults))
        XCTAssertEqual(p.subscriptions, 1)
        XCTAssertEqual(p.releases, 0)
        await model.setEnabled(false, for: .low)
        XCTAssertTrue(model.listening)
        await model.setEnabled(false, for: .high)
        XCTAssertEqual(p.releases, 1)
        XCTAssertNil(p.change)
        XCTAssertFalse(model.listening)
        XCTAssertFalse(BatteryAlerts.needsLaunch(in: p.defaults))
        XCTAssertNil(model.reading.percent)
    }

    @MainActor func testLowOnlyOnBatteryAndSkipsMissingDataAndOnePointBounce() async {
        let p = Probe()
        defer { p.clean() }
        p.emit(32)
        let model = p.session()
        await model.setEnabled(true, for: .low)
        p.emit(18, plugged: true)
        p.emit(18)
        XCTAssertNil(model.delivery)
        p.emit(25, plugged: true)
        p.emit(-1)
        p.emit(20)
        p.emit(20)
        await model.delivery?.value
        p.emit(19)
        p.emit(21)
        p.emit(20)
        await model.delivery?.value
        XCTAssertEqual(p.posted, [.low])
        XCTAssertEqual(p.requests, [true, false])
        p.emit(23)
        p.emit(17)
        await model.delivery?.value
        XCTAssertEqual(p.percentages, [20, 17])
    }

    @MainActor func testUpperLimitNeedsExternalPowerAndSupportsFullyChargedReading() async {
        let p = Probe()
        defer { p.clean() }
        p.emit(79)
        let model = p.session()
        await model.setEnabled(true, for: .high)
        p.emit(80)
        p.emit(81, plugged: true)
        XCTAssertNil(model.delivery)
        p.emit(76)
        p.emit(82, plugged: true)
        await model.delivery?.value
        p.emit(83, plugged: true)
        model.setThreshold(100, for: .high)
        p.emit(100, plugged: true, full: true)
        await model.delivery?.value
        XCTAssertEqual(p.posted, [.high, .high])
        XCTAssertEqual(p.percentages, [82, 100])
    }

    @MainActor func testFirstValidSampleThresholdChangesAndRelaunchNeverBackfill() async {
        let p = Probe()
        defer { p.clean() }
        let model = p.session()
        await model.setEnabled(true, for: .low)
        p.emit(19)
        model.setThreshold(30, for: .low)
        model.setThreshold(51, for: .low)
        p.emit(18)
        XCTAssertNil(model.delivery)
        p.emit(45)
        p.emit(28)
        await model.delivery?.value
        model.shutdown()
        model.shutdown()
        let next = p.session()
        XCTAssertEqual(next.enabled, [.low])
        XCTAssertEqual(next.threshold(.low), 30)
        p.emit(26)
        XCTAssertNil(next.delivery)
        XCTAssertEqual(p.percentages, [28])
        XCTAssertEqual(p.requests, [true, false])
        XCTAssertEqual(p.releases, 1)
        next.shutdown()
        XCTAssertEqual(p.releases, 2)
    }

    @MainActor func testDeniedAndRevokedAuthorizationDoNotLoopOrAskOnBackgroundChange() async {
        let p = Probe()
        defer { p.clean() }
        p.allow = false
        let model = p.session()
        await model.setEnabled(true, for: .low)
        XCTAssertNotNil(model.error)
        XCTAssertFalse(BatteryAlerts.needsLaunch(in: p.defaults))
        XCTAssertEqual(p.subscriptions, 0)
        p.allow = true
        p.emit(51)
        await model.setEnabled(true, for: .low)
        await model.setEnabled(true, for: .high)
        p.allow = false
        p.emit(12)
        await model.delivery?.value
        p.emit(11)
        XCTAssertEqual(p.requests, [true, true, true, false])
        XCTAssertTrue(p.posted.isEmpty)
        XCTAssertTrue(model.enabled.isEmpty)
        XCTAssertNotNil(model.error)
        XCTAssertFalse(model.listening)
        XCTAssertFalse(BatteryAlerts.needsLaunch(in: p.defaults))
    }

    @MainActor func testDeliveryErrorWaitsForAnotherCrossingAndRecovers() async {
        let p = Probe()
        defer { p.clean() }
        p.emit(25)
        let model = p.session()
        await model.setEnabled(true, for: .low)
        p.refusePost = true
        p.emit(20)
        await model.delivery?.value
        p.emit(19)
        await model.delivery?.value
        XCTAssertNotNil(model.error)
        XCTAssertEqual(p.percentages, [20])
        p.refusePost = false
        p.emit(55, plugged: true)
        p.emit(16)
        await model.delivery?.value
        XCTAssertNil(model.error)
        XCTAssertEqual(p.percentages, [20, 16])
    }

    @MainActor func testNoDeliveryIfSourceChangesBeforeAuthorizationCompletes() async {
        let p = Probe()
        defer { p.clean() }
        p.emit(32)
        let model = p.session()
        await model.setEnabled(true, for: .low)
        p.emit(20)
        p.emit(20, plugged: true)
        await model.delivery?.value
        XCTAssertTrue(p.posted.isEmpty)
        p.emit(56, plugged: true)
        p.emit(18)
        let pending = model.delivery
        model.shutdown()
        await pending?.value
        XCTAssertTrue(p.posted.isEmpty)
    }

    @MainActor func testRefreshRecoversMissingEventSourceAndIgnoresInvalidSavedLimits() async {
        let p = Probe()
        defer { p.clean() }
        p.available = false
        p.defaults.set(101, forKey: BatteryAlert.high.thresholdKey)
        p.emit(64)
        let model = p.session()
        model.setVisible(true)
        XCTAssertEqual(model.threshold(.high), 80)
        XCTAssertEqual(model.reading.percent, 64)
        XCTAssertFalse(model.listening)
        p.available = true
        model.refresh()
        XCTAssertTrue(model.listening)
        model.setVisible(false)
        XCTAssertEqual(p.releases, 1)
        XCTAssertTrue(p.requests.isEmpty)
    }
}
