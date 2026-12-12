/**
 * [INPUT]: 导入 VirtualStore 和 VirtualProfile，使用内存配置与模拟连接。
 * [OUTPUT]: 验证缩放、重启恢复、失败重试和连接释放。
 * [POS]: 在无显示器的测试环境中验证配置生命周期，不触发系统屏幕变更。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import OpenBetterDisplay

final class VirtualTests: XCTestCase {
    private final class MemoryDefaults: UserDefaults {
        var records: [String: Data] = [:]
        override func data(forKey key: String) -> Data? { records[key] }
        override func set(_ value: Any?, forKey key: String) { records[key] = value as? Data }
    }

    private final class Connection: VirtualConnection {
        let displayID: UInt32 = 123
    }

    func testHiDPIUsesLogicalDimensions() {
        var profile = VirtualProfile(id: 1, name: "测试")
        XCTAssertNil(profile.problem)
        XCTAssertEqual(profile.pixels, "3840 × 2160")
        profile.hiDPI = false
        XCTAssertEqual(profile.pixels, "1920 × 1080")
        profile.width = 0
        XCTAssertNotNil(profile.problem)
        profile.width = 1280
        profile.refreshRate = .nan
        XCTAssertNotNil(profile.problem)
    }

    @MainActor
    func testRestoreUsesStableSerialAndSkipsOfflineProfiles() async {
        let defaults = MemoryDefaults()
        let store = VirtualStore(defaults: defaults) { _ in Connection() }
        let primary = store.draft()
        store.save(primary)
        store.save(store.draft())
        store.setRestore(true, for: primary.id)

        var attempts: [UInt32] = []
        weak var connection: Connection?
        let restored = VirtualStore(defaults: defaults) { profile in
            attempts.append(profile.id)
            let result = Connection()
            connection = result
            return result
        }
        restored.restore()
        restored.restore()
        XCTAssertEqual(restored.profiles.count, 2)
        XCTAssertEqual(attempts, [primary.id])
        XCTAssertEqual(restored.connections[primary.id]?.displayID, 123)

        XCTAssertNotNil(connection)
        restored.disconnect(primary.id)
        XCTAssertNil(connection)
        XCTAssertEqual(restored.profiles.count, 2)
        restored.remove(primary.id)
        let restarted = VirtualStore(defaults: defaults) { _ in Connection() }
        restarted.restore()
        XCTAssertEqual(restarted.profiles.count, 1)
        XCTAssertTrue(restarted.connections.isEmpty)
    }

    @MainActor
    func testFailedConnectionCanBeRetried() async {
        var available = false
        let store = VirtualStore(defaults: MemoryDefaults()) { _ in
            guard available else { throw CocoaError(.featureUnsupported) }
            return Connection()
        }
        let profile = store.draft()
        store.save(profile)
        store.connect(profile)
        XCTAssertNotNil(store.failures[profile.id])
        XCTAssertTrue(store.connections.isEmpty)
        available = true
        store.connect(profile)
        XCTAssertNil(store.failures[profile.id])
        XCTAssertEqual(store.connections.count, 1)
    }
}
