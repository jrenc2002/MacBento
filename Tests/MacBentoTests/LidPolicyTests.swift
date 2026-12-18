/**
 * [INPUT]: 模拟铰链报告、在线清单、内屏身份与角度页可见性，显式确认系统已完成的动作。
 * [OUTPUT]: 验证仅内屏时按需停读与重新取样、睡眠授权、外屏拔插、开盖恢复与唤醒后的再判断、失败重检重试、单屏兜底点亮及重启接管。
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

    func testPauseRequiresTwoValidReadingsAfterEachRestartOrReadFailure() {
        var policy = LidPolicy()
        func canPause() -> Bool {
            policy.canPause(active: panel, online: [panel.id], external: .none,
                            sleepWhenAlone: false, showingAngle: false)
        }
        XCTAssertFalse(canPause())
        XCTAssertNil(policy.sample(0))
        XCTAssertFalse(canPause())
        XCTAssertEqual(policy.sample(0), true)
        XCTAssertTrue(canPause())
        policy.resetSamples()
        XCTAssertFalse(canPause())
        XCTAssertNil(policy.sample(0))
        XCTAssertNil(policy.sample(nil))
        XCTAssertFalse(canPause())
        XCTAssertNil(policy.sample(17))
        XCTAssertFalse(canPause())
        XCTAssertEqual(policy.sample(21), false)
        XCTAssertTrue(canPause())
    }

    func testPauseRequiresExactlyOneOnlineBuiltInDisplayAndNoLiveAngleOrSleep() {
        var policy = LidPolicy()
        _ = policy.sample(0)
        _ = policy.sample(0)
        func canPause(active: DisplayEndpoint?, online: [UInt32], external: LidPolicy.External = .none,
                      sleep: Bool = false, visible: Bool = false) -> Bool {
            policy.canPause(active: active, online: online, external: external,
                            sleepWhenAlone: sleep, showingAngle: visible)
        }
        XCTAssertTrue(canPause(active: panel, online: [panel.id]))
        XCTAssertFalse(canPause(active: nil, online: [panel.id]))
        XCTAssertFalse(canPause(active: panel, online: []))
        XCTAssertFalse(canPause(active: panel, online: [42]))
        // 虚拟屏不作为实体外屏，但此时也不能认定只有内屏在线。
        XCTAssertFalse(canPause(active: panel, online: [panel.id, 42]))
        XCTAssertFalse(canPause(active: panel, online: [panel.id, 42], external: .independent))
        XCTAssertFalse(canPause(active: panel, online: [panel.id], external: .unavailable))
        XCTAssertFalse(canPause(active: panel, online: [panel.id], sleep: true))
        XCTAssertFalse(canPause(active: panel, online: [panel.id], visible: true))
    }

    func testPendingActionOrOwnedStateKeepsMonitoringUntilRestored() {
        var policy = LidPolicy()
        func canPause() -> Bool {
            policy.canPause(active: panel, online: [panel.id], external: .none,
                            sleepWhenAlone: false, showingAngle: false)
        }
        _ = policy.sample(0)
        _ = policy.sample(0)
        XCTAssertEqual(policy.next(closed: true, active: panel, external: .independent), .disconnect(panel))
        XCTAssertFalse(canPause())
        policy.confirm(.disconnect(panel))
        XCTAssertFalse(canPause())
        policy.resetSamples()
        XCTAssertNil(policy.sample(0))
        XCTAssertEqual(policy.sample(0), true)
        XCTAssertEqual(policy.next(closed: true, active: nil, external: .none), .restore(panel))
        XCTAssertFalse(canPause())
        policy.confirm(.restore(panel))
        XCTAssertTrue(canPause())
        policy.confirm(.sleep)
        XCTAssertFalse(canPause())
        policy.confirm(.wake)
        XCTAssertTrue(canPause())
    }

    func testRestartDiscardsOldAngleWithoutRetryingFailedActions() {
        var policy = LidPolicy()
        _ = policy.sample(0)
        _ = policy.sample(0)
        XCTAssertEqual(policy.next(closed: true, active: panel, external: .independent), .disconnect(panel))
        policy.resetSamples()
        XCTAssertNil(policy.sample(0))
        XCTAssertEqual(policy.sample(0), true)
        XCTAssertNil(policy.next(closed: true, active: panel, external: .independent))
        policy.retry()
        XCTAssertEqual(policy.next(closed: true, active: panel, external: .independent), .disconnect(panel))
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

    func testFailedRestoreRetriesAfterResetSamples() {
        var policy = LidPolicy()
        policy.confirm(.disconnect(panel))
        XCTAssertEqual(policy.next(closed: false, active: nil, external: .independent), .restore(panel))
        // 首次恢复未确认即失败，屏幕变化或唤醒重检后必须允许再次尝试恢复。
        policy.resetSamples()
        XCTAssertNil(policy.sample(20))
        XCTAssertEqual(policy.sample(22), false)
        XCTAssertEqual(policy.next(closed: false, active: nil, external: .independent), .restore(panel))
    }

    func testFailedWakeRetriesAfterResetSamples() {
        var policy = LidPolicy()
        policy.confirm(.sleep)
        XCTAssertEqual(policy.next(closed: false, active: panel, external: .none, sleepWhenAlone: true), .wake)
        // 首次唤醒未确认即失败，重检后必须允许再次尝试唤醒。
        policy.resetSamples()
        XCTAssertEqual(policy.next(closed: false, active: panel, external: .none, sleepWhenAlone: true), .wake)
    }

    func testSingleScreenOpenLidRecoversMissingBuiltInWhenNoExternalExists() {
        var policy = LidPolicy()
        // 有独立外屏且非本策略托管断开时，不越权恢复内建屏。
        XCTAssertNil(policy.next(closed: false, active: nil, external: .independent, missingBuiltIn: panel))
        // 合盖时不会误触发恢复。
        XCTAssertNil(policy.next(closed: true, active: nil, external: .none, missingBuiltIn: panel))
        // 单开笔记本且无外接实体屏时，开盖黑屏必须兜底点亮。
        XCTAssertEqual(policy.next(closed: false, active: nil, external: .none, missingBuiltIn: panel), .restore(panel))
        XCTAssertNil(policy.next(closed: false, active: nil, external: .none, missingBuiltIn: panel))
        policy.resetSamples()
        XCTAssertEqual(policy.next(closed: false, active: nil, external: .none, missingBuiltIn: panel), .restore(panel))
        policy.confirm(.restore(panel))
        XCTAssertNil(policy.next(closed: false, active: panel, external: .none, missingBuiltIn: nil))
    }

    @MainActor func testPersistedDisconnectedDisplayIsAdoptedAcrossControllerRestart() throws {
        let suite = "MacBentoTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let offline = DisplayEndpoint(id: 0x7FFF_0001, uuid: "persisted-\(UUID().uuidString)", name: "内建显示屏")
        let store = DisplayRecoveryStore(defaults: defaults)
        store.saveLidDisconnected(offline)
        let restarted = LidModeController(defaults: defaults)
        XCTAssertEqual(restarted.pendingRestoreDisplay, offline)
        store.saveLidDisconnected(nil)
        XCTAssertNil(LidModeController(defaults: defaults).pendingRestoreDisplay)
    }
}
