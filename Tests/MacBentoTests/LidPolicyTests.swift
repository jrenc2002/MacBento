/**
 * [INPUT]: 模拟铰链报告、内建屏和外接屏状态，显式确认系统已完成的动作。
 * [OUTPUT]: 验证无外屏默认不睡眠、单独授权、外屏拔插、开盖恢复与唤醒后的再判断。
 * [POS]: 不连接真实设备，不调用显示器睡眠或唤醒接口。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class LidPolicyTests: XCTestCase {
    private let panel = DisplayEndpoint(id: 1, uuid: "panel", name: "内建显示屏")

    func testZeroMustRepeatAndAReadErrorBreaksTheSequence() {
        var policy = LidPolicy()
        XCTAssertNil(policy.sample(0))
        XCTAssertNil(policy.sample(nil))
        XCTAssertNil(policy.sample(0))
        XCTAssertEqual(policy.sample(0), true)
        XCTAssertNil(policy.sample(1))
        XCTAssertNil(policy.sample(0))
        XCTAssertNil(policy.sample(5))
        XCTAssertEqual(policy.sample(22), false)
    }

    func testDefaultLeavesOnlyPanelAwakeEvenAfterUnplugging() {
        var policy = LidPolicy()
        XCTAssertNil(policy.next(closed: true, active: panel, external: .none))
        XCTAssertEqual(policy.next(closed: true, active: panel, external: .independent), .disconnect(panel))
        policy.confirm(.disconnect(panel))
        XCTAssertEqual(policy.next(closed: true, active: nil, external: .none), .restore(panel))
        policy.confirm(.restore(panel))
        XCTAssertNil(policy.next(closed: true, active: panel, external: .none))
    }

    func testNoExternalSleepsOnlyOnceWithoutDisconnectingTheLastPanel() {
        var policy = LidPolicy()
        XCTAssertEqual(policy.next(closed: true, active: panel, external: .none, sleepWhenAlone: true), .sleep)
        policy.confirm(.sleep)
        XCTAssertNil(policy.next(closed: true, active: panel, external: .none, sleepWhenAlone: true))
        XCTAssertEqual(policy.next(closed: false, active: panel, external: .none, sleepWhenAlone: true), .wake)
        policy.confirm(.wake)
        XCTAssertNil(policy.next(closed: false, active: panel, external: .none))
    }

    @MainActor func testLegacyPreferenceDoesNotOptIntoSleep() throws {
        let suite = "MacBentoTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertFalse(LidModeController(defaults: defaults).sleepWhenAlone)
        defaults.set(true, forKey: LidModeController.preference)
        let controller = LidModeController(defaults: defaults)
        XCTAssertFalse(controller.sleepWhenAlone)
        controller.sleepWhenAlone = true
        XCTAssertTrue(LidModeController(defaults: defaults).sleepWhenAlone)
        controller.sleepWhenAlone = false
        XCTAssertFalse(LidModeController(defaults: defaults).sleepWhenAlone)
        XCTAssertTrue(defaults.bool(forKey: LidModeController.preference))
    }

    func testAwakenedPanelNeedsAConfirmedOptInToSleepAgain() {
        var policy = LidPolicy()
        policy.confirm(.sleep)
        XCTAssertNil(policy.next(closed: true, active: panel, external: .none,
                                 sleepWhenAlone: true, panelAsleep: true))
        XCTAssertEqual(policy.next(closed: true, active: panel, external: .none,
                                   sleepWhenAlone: true, panelAsleep: false), .sleep)
        XCTAssertNil(policy.next(closed: true, active: panel, external: .none,
                                 sleepWhenAlone: true, panelAsleep: false))
        policy.confirm(.sleep)
        XCTAssertNil(policy.next(closed: true, active: panel, external: .none, panelAsleep: false))
        XCTAssertFalse(policy.sleeping)
    }

    func testDisablingSleepWakesOnlyOwnedSleep() {
        var policy = LidPolicy()
        XCTAssertNil(policy.next(closed: true, active: panel, external: .none,
                                 sleepWhenAlone: true, panelAsleep: true))
        XCTAssertNil(policy.next(closed: false, active: panel, external: .none, panelAsleep: true))
        policy.confirm(.sleep)
        XCTAssertEqual(policy.next(closed: true, active: panel, external: .none, panelAsleep: true), .wake)
        policy.confirm(.wake)
        XCTAssertNil(policy.next(closed: true, active: panel, external: .none))
    }

    func testOpenRestoresOnlyThePanelWeDisconnected() {
        var policy = LidPolicy()
        XCTAssertNil(policy.next(closed: true, active: nil, external: .independent))
        XCTAssertNil(policy.next(closed: false, active: nil, external: .independent))
        XCTAssertEqual(policy.next(closed: true, active: panel, external: .independent), .disconnect(panel))
        policy.confirm(.disconnect(panel))
        XCTAssertNil(policy.next(closed: true, active: nil, external: .independent))
        XCTAssertEqual(policy.next(closed: false, active: nil, external: .independent), .restore(panel))
        policy.confirm(.restore(panel))
        XCTAssertNil(policy.next(closed: false, active: panel, external: .independent))
    }

    func testUnplugRestoresBeforeDisplaySleepAndPlugWakesBeforeDisconnect() {
        var policy = LidPolicy()
        policy.confirm(.disconnect(panel))
        XCTAssertEqual(policy.next(closed: true, active: nil, external: .none), .restore(panel))
        policy.confirm(.restore(panel))
        XCTAssertEqual(policy.next(closed: true, active: panel, external: .none, sleepWhenAlone: true), .sleep)
        policy.confirm(.sleep)
        XCTAssertEqual(policy.next(closed: true, active: panel, external: .independent), .wake)
        policy.confirm(.wake)
        XCTAssertEqual(policy.next(closed: true, active: panel, external: .independent), .disconnect(panel))
    }

    func testUnavailableExternalAndFailedDisconnectLeaveTheDesktopAlone() {
        var policy = LidPolicy()
        XCTAssertNil(policy.next(closed: true, active: panel, external: .unavailable))
        XCTAssertEqual(policy.next(closed: true, active: panel, external: .independent), .disconnect(panel))
        XCTAssertNil(policy.next(closed: true, active: panel, external: .independent))
        XCTAssertNil(policy.owned)
        policy.retry()
        XCTAssertEqual(policy.next(closed: true, active: panel, external: .independent), .disconnect(panel))
        XCTAssertNil(policy.next(closed: false, active: nil, external: .independent))
    }
}
