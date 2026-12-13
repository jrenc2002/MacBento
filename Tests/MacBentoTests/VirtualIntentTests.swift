/**
 * [INPUT]: 注入内存连接、模拟桌面状态与独立偏好域。
 * [OUTPUT]: 验证虚拟屏快捷指令的身份、重复调用、断开保护与异步失败清理。
 * [POS]: 不创建真实虚拟屏。实机串联切换交给 LiveVirtualTests。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class VirtualIntentTests: XCTestCase {
    private final class Connection: VirtualConnection {
        let displayID: UInt32 = 91
        @MainActor func start(_ profile: VirtualProfile, failure: @escaping @MainActor (String) -> Void) {}
    }

    private let profile = VirtualProfile(id: 16, name: "工作")
    @MainActor private func store() throws -> VirtualStore {
        let suite = "MacBento.test.virtual." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let store = VirtualStore(defaults: defaults) { _ in Connection() }
        store.save(profile)
        return store
    }

    func testSavedSerialSurvivesRenameButNeverFallsBackToName() throws {
        let selected = ShortcutVirtualDisplay(profile)
        var renamed = profile
        renamed.name = "重新命名"
        let other = VirtualProfile(id: 17, name: profile.name)
        XCTAssertEqual(try selected.resolve(in: [other, renamed]), renamed)
        XCTAssertThrowsError(try selected.resolve(in: [other]))
        XCTAssertThrowsError(try selected.resolve(in: [renamed, profile]))
    }

    @MainActor func testRepeatedRequestsPreserveOwnershipAndPreferences() async throws {
        let store = try store()
        let action = VirtualAutomation(store: store, state: { _, _ in
            store.connections.isEmpty ? .offline : .ready
        }, canDisconnect: { _ in true })
        let id = profile.id
        XCTAssertFalse(try action.connected(profile))
        store.connect(profile, automatic: true)
        try await action.set(true, for: profile)
        XCTAssertTrue(store.automaticConnections.contains(id))
        try await action.set(false, for: profile)
        try await action.set(false, for: profile)
        XCTAssertFalse(try action.connected(profile))
        try await action.set(true, for: profile)
        XCTAssertTrue(try action.connected(profile))
        XCTAssertTrue(store.automaticConnections.isEmpty)
        XCTAssertEqual(store.profiles, [profile])
    }

    @MainActor func testNoFallbackDesktopAndChangedIdentityKeepExistingConnection() async throws {
        let store = try store()
        store.connect(profile)
        for state in [VirtualAutomation.State.ready, .changed, .offline] {
            let action = VirtualAutomation(store: store, state: { _, _ in state },
                                           canDisconnect: { _ in state != .ready })
            do {
                try await action.set(false, for: profile)
                XCTFail("未确认独立桌面或设备身份")
            } catch {}
            XCTAssertNotNil(store.connections[profile.id])
        }
    }

    @MainActor func testVerificationFailureReleasesOnlyNewConnection() async throws {
        let store = try store()
        let action = VirtualAutomation(store: store, state: { _, _ in .changed }, canDisconnect: { _ in true })
        do {
            try await action.set(true, for: profile)
            XCTFail("错误身份不能通过核验")
        } catch {}
        XCTAssertTrue(store.connections.isEmpty)
        store.connect(profile)
        XCTAssertThrowsError(try action.connected(profile))
        XCTAssertFalse(DisplayTrial.shared.busy)
    }

    @MainActor func testReplacementSurvivesEarlierRequestFailure() async throws {
        let store = try store()
        let action = VirtualAutomation(store: store, state: { profile, _ in
            store.disconnect(profile.id)
            store.connect(profile, automatic: true)
            return .starting
        }, canDisconnect: { _ in true })
        do {
            try await action.set(true, for: profile)
            XCTFail("替代连接不能确认上次请求")
        } catch {}
        XCTAssertTrue(store.automaticConnections.contains(profile.id))
        XCTAssertNotNil(store.connections[profile.id])
    }

    @MainActor func testModePreviewBlocksNewConnection() async throws {
        let store = try store()
        let action = VirtualAutomation(store: store, state: { _, _ in .ready }, canDisconnect: { _ in true })
        XCTAssertTrue(DisplayTrial.shared.reserve(.signal))
        defer { DisplayTrial.shared.release(.signal) }
        do {
            try await action.set(true, for: profile)
            XCTFail("试用期间不能新增桌面")
        } catch {}
        XCTAssertTrue(store.connections.isEmpty)
        XCTAssertTrue(DisplayTrial.shared.busy)
    }
}
