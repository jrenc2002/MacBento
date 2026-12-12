/**
 * [INPUT]: 独立偏好域、模拟的在线 UUID、可注入的电源请求与连续时钟截止点。
 * [OUTPUT]: 验证默认不申请、限时取消、全局和按屏重叠、身份重复、错误恢复和退出。
 * [POS]: Power 离线测试。不会改变真实睡眠、屏幕或用户偏好。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import XCTest
@testable import MacBento

final class AwakeSessionTests: XCTestCase {
    @MainActor private final class Probe {
        let suite = "MacBento.Power." + UUID().uuidString
        lazy var defaults = UserDefaults(suiteName: suite)!
        var online = [String]()
        var scans = 0
        var acquired = [AwakeScope]()
        var released = [UInt32]()
        var refuse = false
        var locked = false

        func session() -> AwakeSession {
            let backend = IdlePower(acquire: { [self] scope in
                guard !refuse else { return nil }
                acquired.append(scope)
                return UInt32(acquired.count)
            }, release: { [self] token in
                guard !locked else { return false }
                released.append(token)
                return true
            })
            return AwakeSession(defaults: defaults, power: backend) { [self] in scans += 1; return online }
        }

        func clean() { defaults.removePersistentDomain(forName: suite) }
    }

    @MainActor func testNoPollingOrRequestAtRestAndLidOptionStaysSeparate() async {
        let p = Probe()
        defer { p.clean() }
        p.defaults.set(true, forKey: LidModeController.preference)
        let model = p.session()
        model.refresh()
        XCTAssertNil(model.active)
        XCTAssertFalse(model.hasRequests)
        XCTAssertTrue(p.acquired.isEmpty)
        model.start(.mac, for: .hour)
        XCTAssertEqual(model.active, .mac)
        model.clear()
        XCTAssertEqual(p.scans, 0)
        XCTAssertTrue(p.defaults.bool(forKey: LidModeController.preference))
        XCTAssertNil(p.defaults.object(forKey: LidModeController.sleepPreference))
    }

    @MainActor func testMonotonicDeadlineAndSupersededTimeout() async throws {
        let p = Probe()
        defer { p.clean() }
        let model = p.session()
        model.start(.displays, for: .quarter)
        let first = try XCTUnwrap(model.temporary?.deadline)
        model.start(.displays, for: .twoHours)
        let second = try XCTUnwrap(model.temporary?.deadline)
        model.expire(at: first)
        model.expire(at: second.advanced(by: .milliseconds(-1)))
        XCTAssertEqual(model.active, .displays)
        XCTAssertEqual(p.acquired, [.displays])
        model.expire(at: second)
        model.expire(at: second)
        XCTAssertNil(model.active)
        XCTAssertNil(model.temporary)
        XCTAssertEqual(p.released, [1])
    }

    @MainActor func testUntilQuitAndTemporaryRequestsDoNotPersist() async {
        let p = Probe()
        defer { p.clean() }
        let model = p.session()
        model.start(.mac, for: .untilQuit)
        XCTAssertNil(model.temporary?.deadline)
        model.expire(at: .now.advanced(by: .seconds(86_400)))
        XCTAssertEqual(model.active, .mac)
        model.shutdown()
        model.shutdown()
        XCTAssertEqual(p.released, [1])
        XCTAssertFalse(p.session().hasRequests)
    }

    @MainActor func testUniqueOnlineScreenWinsThenFallsBackToMac() async {
        let p = Probe(), id = UUID().uuidString
        defer { p.clean() }
        let model = p.session()
        model.start(.mac, for: .hour)
        model.setDisplay(id, name: "示例")
        p.online = [id, id]
        model.refresh()
        XCTAssertEqual(model.active, .mac)
        p.online = [id]
        model.refresh()
        model.refresh()
        XCTAssertEqual(model.active, .displays)
        model.setAlways(true)
        p.online.removeAll()
        model.refresh()
        XCTAssertEqual(model.active, .displays)
        model.setAlways(false)
        XCTAssertEqual(model.active, .mac)
        model.clear()
        XCTAssertEqual(p.acquired, [.mac, .displays, .mac])
        XCTAssertEqual(p.released, [1, 2, 3])
        XCTAssertFalse(model.hasRequests)
    }

    @MainActor func testPersistentRequestsRestoreAndClearOfflineScreens() async {
        let p = Probe(), first = UUID().uuidString, second = UUID().uuidString
        defer { p.clean() }
        let model = p.session()
        model.setDisplay(first, name: "同名屏幕")
        model.setDisplay(second, name: "同名屏幕")
        model.setAlways(true)
        model.shutdown()
        let next = p.session()
        XCTAssertTrue(next.always)
        XCTAssertEqual(next.displays.count, 2)
        next.refresh()
        XCTAssertEqual(next.active, .displays)
        next.setAlways(false)
        XCTAssertNil(next.active)
        p.online = [first]
        next.refresh()
        XCTAssertEqual(next.matched, [first])
        next.clear()
        XCTAssertFalse(p.session().hasRequests)
        XCTAssertEqual(p.released, [1, 2, 3])
    }

    @MainActor func testRefusedPowerRequestAndFailedReleaseCanRetry() async {
        let p = Probe()
        defer { p.clean() }
        let model = p.session()
        p.refuse = true
        model.start(.displays, for: .hour)
        XCTAssertNil(model.temporary)
        XCTAssertNil(model.active)
        XCTAssertNotNil(model.error)
        p.refuse = false
        model.start(.displays, for: .hour)
        p.locked = true
        model.endTemporary()
        XCTAssertEqual(model.active, .displays)
        XCTAssertNotNil(model.error)
        p.locked = false
        model.refresh()
        XCTAssertNil(model.active)
        XCTAssertNil(model.error)
        XCTAssertEqual(p.released, [1])
    }

    @MainActor func testMenuUsesSameDurationAndEndAction() async throws {
        _ = NSApplication.shared
        let p = Probe()
        defer { p.clean() }
        let model = p.session()
        let item = model.menuItem()
        let choices = try XCTUnwrap(item.submenu?.items.first?.submenu)
        XCTAssertEqual(choices.items.count, AwakeLength.allCases.count)
        choices.performActionForItem(at: 0)
        XCTAssertEqual(model.temporary?.scope, .mac)
        XCTAssertEqual(model.temporary?.length, .quarter)
        model.menuItem().submenu?.performActionForItem(at: 0)
        XCTAssertNil(model.temporary)
        XCTAssertEqual(p.released, [1])
    }
}
