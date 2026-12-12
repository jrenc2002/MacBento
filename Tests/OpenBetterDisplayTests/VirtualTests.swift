/**
 * [INPUT]: 导入 VirtualStore 和 VirtualProfile，使用内存配置与模拟连接。
 * [OUTPUT]: 验证精确缩放和极值、模式合并、旧配置兼容、恢复、重试和释放。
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

    func testScaledModesPreserveAspectAndRateInBothOrientations() {
        for (width, height) in [(3840, 2160), (2160, 3840), (3440, 1440), (1366, 768)] {
            let original = VirtualMode(width: UInt32(width), height: UInt32(height), refreshRate: 59.94)
            let scaled = original.scaled
            XCTAssertFalse(scaled.isEmpty)
            XCTAssertEqual(scaled.count, Set(scaled).count)
            var previous = original
            for mode in scaled {
                XCTAssertEqual(mode.width * original.height, mode.height * original.width)
                XCTAssertEqual(mode.refreshRate, 59.94)
                XCTAssertLessThan(mode.width, previous.width)
                XCTAssertLessThan(mode.height, previous.height)
                previous = mode
            }
        }
    }

    func testManualModeWinsOverAutomaticAndRetainsAlternativeRefreshRates() {
        var profile = VirtualProfile(id: 5, name: "远程屏")
        let hd = VirtualMode(width: 1280, height: 720, refreshRate: 60)
        XCTAssertTrue(profile.automaticModes.contains(hd))
        profile.customModes = [hd, VirtualMode(width: 1920, height: 1080, refreshRate: 120)]
        XCTAssertNil(profile.problem)
        XCTAssertFalse(profile.automaticModes.contains(hd))
        XCTAssertEqual(Array(profile.modes.prefix(3)), [profile.primary] + profile.customModes)
        XCTAssertEqual(profile.modes.count, Set(profile.modes).count)
        profile.includeScaledModes = false
        XCTAssertEqual(profile.modes.count, 3)
        profile.customModes.append(hd)
        XCTAssertNotNil(profile.problem)
    }

    func testScalingBoundariesAndInvalidInputsDoNotOverflow() {
        var profile = VirtualProfile(id: 17, name: "边界")
        profile.width = .max
        profile.height = .max
        XCTAssertEqual(profile.pixels, "8589934590 × 8589934590")
        XCTAssertNotNil(profile.problem)
        XCTAssertTrue(profile.automaticModes.isEmpty)
        XCTAssertFalse(profile.primary.scaled.isEmpty)
        profile.height = 0
        XCTAssertTrue(profile.primary.scaled.isEmpty)
        profile.width = 8192
        profile.height = 4320
        XCTAssertNil(profile.problem)
        profile.customModes = [VirtualMode(width: 8193, height: 4320, refreshRate: 60)]
        XCTAssertNotNil(profile.problem)
        profile.hiDPI = false
        XCTAssertNil(profile.problem)
        profile.customModes[0].refreshRate = .infinity
        XCTAssertNotNil(profile.problem)
    }

    @MainActor
    func testLegacySingleModeRestoresWithoutChangingModesUntilEdited() async throws {
        let defaults = MemoryDefaults()
        defaults.records["virtualDisplays.v1"] = Data("""
        [{"id":1,"name":"原屏","width":1920,"height":1080,"hiDPI":true,
          "refreshRate":60,"restoreOnLaunch":true}]
        """.utf8)
        var requested: [[VirtualMode]] = []
        let connect: (VirtualProfile) -> Connection = { profile in
            requested.append(profile.modes)
            return Connection()
        }
        let previous = VirtualStore(defaults: defaults, connect: connect)
        var profile = try XCTUnwrap(previous.profiles.first)
        previous.restore()
        XCTAssertEqual(requested, [[profile.primary]])
        previous.disconnect(profile.id)
        profile.includeScaledModes = true
        profile.customModes = [VirtualMode(width: 1920, height: 1080, refreshRate: 120)]
        previous.save(profile)
        let updated = VirtualStore(defaults: defaults, connect: connect)
        updated.restore()
        XCTAssertEqual(requested, [[profile.primary], profile.modes])
        XCTAssertEqual(updated.profiles, [profile])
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
