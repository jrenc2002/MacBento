/**
 * [INPUT]: 将模拟桌面、内存配置与模拟连接传给 VirtualStore。
 * [OUTPUT]: 验证首选模式反馈、物理尺寸、百分比档位上限、方向切换、旧配置恢复、实体屏关联与手动覆盖。
 * [POS]: 在无显示器的测试环境中验证配置生命周期，不触发系统屏幕变更。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class VirtualTests: XCTestCase {
    private final class MemoryDefaults: UserDefaults {
        var records: [String: Data] = [:]
        override func data(forKey key: String) -> Data? { records[key] }
        override func set(_ value: Any?, forKey key: String) { records[key] = value as? Data }
    }

    private final class Connection: VirtualConnection {
        let displayID: UInt32 = 123
        var report: (@MainActor (String) -> Void)?
        @MainActor func start(_ profile: VirtualProfile, failure: @escaping @MainActor (String) -> Void) {
            report = failure
        }
    }

    @MainActor
    func testDisconnectedSessionCannotReportAStartupFailureForItsReplacement() async {
        let store = VirtualStore(defaults: MemoryDefaults()) { _ in Connection() }
        let profile = store.draft()
        store.save(profile, connectManually: true)
        let first = store.connections[profile.id] as? Connection
        first?.report?("模式不支持")
        XCTAssertEqual(store.failures[profile.id], "模式不支持")
        store.disconnect(profile.id)
        store.connect(profile)
        first?.report?("已断开的连接")
        XCTAssertNil(store.failures[profile.id])
    }

    // MARK: - 使用内建屏标记跳过系统探测。所有编号、名称和连接均为测试数据。

    private func screen(_ uuid: String, id: UInt32, name: String = "测试屏") -> DisplayInfo {
        let mode = DisplayMode(width: 1920, height: 1080, pixelWidth: 3840, pixelHeight: 2160, milliHz: 60_000)
        return DisplayInfo(id: id, uuid: uuid, name: name, builtIn: true, primary: false,
                           current: mode, modes: [mode])
    }

    @MainActor
    func testAnyLinkedScreenOwnsOneConnectionAndIgnoresVirtualFeedback() async {
        var attempts = 0
        weak var connection: Connection?
        let store = VirtualStore(defaults: MemoryDefaults()) { _ in
            attempts += 1
            let result = Connection()
            connection = result
            return result
        }
        var profile = store.draft()
        profile.link.members = ["A": "左", "B": "右"]
        store.save(profile)
        let a = screen("A", id: 1)
        let b = screen("B", id: 2)
        store.update(screens: [a])
        XCTAssertEqual(store.automaticConnections, [profile.id])
        let own = screen("virtual", id: 123)
        store.update(screens: [a, own])
        XCTAssertNil(store.physicalScreens["virtual"])
        store.update(screens: [b, a, own])
        store.update(screens: [b])
        XCTAssertEqual(attempts, 1)
        XCTAssertNotNil(connection)
        store.update(screens: [own])
        XCTAssertNil(connection)
        XCTAssertTrue(store.automaticConnections.isEmpty)
        store.update(screens: [screen("A", id: 42, name: "改名")])
        XCTAssertEqual(attempts, 2)
    }

    @MainActor
    func testAllLinkedScreensTakePrecedenceOverLaunchAndRestoreByUUID() async {
        let defaults = MemoryDefaults()
        let original = VirtualStore(defaults: defaults) { _ in Connection() }
        var profile = original.draft()
        profile.restoreOnLaunch = true
        profile.link = VirtualLink(members: ["A": "同名", "B": "同名"], requireAll: true)
        original.save(profile)
        let store = VirtualStore(defaults: defaults) { _ in Connection() }
        let a = screen("A", id: 1)
        let b = screen("B", id: 2)
        store.restore(screens: [a, screen("C", id: 3, name: "同名")])
        XCTAssertEqual(store.profiles.first?.link, profile.link)
        XCTAssertTrue(store.connections.isEmpty)
        store.update(screens: [a, b])
        XCTAssertEqual(store.automaticConnections, [profile.id])
        store.update(screens: [b])
        XCTAssertTrue(store.connections.isEmpty)
        let onlineAtLaunch = VirtualStore(defaults: defaults) { _ in Connection() }
        onlineAtLaunch.restore(screens: [a, b])
        XCTAssertEqual(onlineAtLaunch.automaticConnections, [profile.id])
    }

    @MainActor
    func testManualDisconnectPausesUntilNextMatchAndManualConnectSurvivesRemoval() async {
        var attempts = 0
        let store = VirtualStore(defaults: MemoryDefaults()) { _ in
            attempts += 1
            return Connection()
        }
        var profile = store.draft()
        profile.link.members = ["A": "左", "B": "右"]
        let a = screen("A", id: 1)
        let b = screen("B", id: 2)
        store.update(screens: [a])
        store.save(profile)
        XCTAssertEqual(attempts, 1)
        store.disconnect(profile.id)
        store.update(screens: [a])
        store.update(screens: [b, a])
        store.update(screens: [b])
        XCTAssertTrue(store.connections.isEmpty)
        store.update(screens: [])
        store.update(screens: [b])
        XCTAssertEqual(attempts, 2)
        store.connect(profile)
        XCTAssertTrue(store.automaticConnections.isEmpty)
        store.update(screens: [])
        XCTAssertNotNil(store.connections[profile.id])
        XCTAssertEqual(attempts, 2)
        store.disconnect(profile.id)
        store.save(profile, connectManually: true)
        store.update(screens: [a])
        store.update(screens: [])
        XCTAssertEqual(attempts, 3)
        XCTAssertNotNil(store.connections[profile.id])
    }

    @MainActor
    func testFailedRuleDoesNotRetryUntilConditionReactivates() async {
        var attempts = 0
        let store = VirtualStore(defaults: MemoryDefaults()) { _ in
            attempts += 1
            if attempts == 1 { throw CocoaError(.featureUnsupported) }
            return Connection()
        }
        var profile = store.draft()
        profile.link.members = ["A": "左"]
        store.save(profile)
        let a = screen("A", id: 1)
        store.update(screens: [a])
        XCTAssertNotNil(store.failures[profile.id])
        store.update(screens: [a, screen("C", id: 3)])
        store.update(screens: [a])
        XCTAssertEqual(attempts, 1)
        store.update(screens: [])
        store.update(screens: [a])
        XCTAssertEqual(attempts, 2)
        XCTAssertNil(store.failures[profile.id])
        store.remove(profile.id)
        store.update(screens: [])
        store.update(screens: [a])
        XCTAssertTrue(store.connections.isEmpty)
        XCTAssertEqual(attempts, 2)
    }

    // MARK: - 物理尺寸按首选渲染分辨率计算，不跟随其他档位。

    func testInchesAndPPIUsePrimaryRenderedPixels() throws {
        var profile = VirtualProfile(id: 2, name: "桌面")
        profile.customModes = [VirtualMode(width: 3840, height: 2160, refreshRate: 30)]
        profile.size = .inches(27)
        let retina = try XCTUnwrap(profile.physicalSize)
        XCTAssertEqual(retina.pixelsPerInch, hypot(3840, 2160) / 27, accuracy: 0.0001)
        XCTAssertEqual(hypot(retina.millimeters.width, retina.millimeters.height), 27 * 25.4, accuracy: 0.0001)
        profile.hiDPI = false
        let standard = try XCTUnwrap(profile.physicalSize)
        XCTAssertEqual(standard.millimeters, retina.millimeters)
        XCTAssertEqual(standard.pixelsPerInch * 2, retina.pixelsPerInch, accuracy: 0.0001)
        profile.size = .pixelsPerInch(160)
        let fixed = try XCTUnwrap(profile.physicalSize)
        XCTAssertEqual(fixed.millimeters.width, 1920 * 25.4 / 160, accuracy: 0.0001)
        profile.hiDPI = true
        let doubled = try XCTUnwrap(profile.physicalSize)
        XCTAssertEqual(doubled.millimeters.width, 2 * fixed.millimeters.width, accuracy: 0.0001)
        XCTAssertEqual(doubled.pixelsPerInch, 160)
    }

    func testInvalidSizeAndDraftUnitConversion() throws {
        var profile = VirtualProfile(id: 7, name: "测试")
        for invalid in [0, -1, Double.infinity, .nan, .leastNonzeroMagnitude, .greatestFiniteMagnitude] {
            for setting in [VirtualSize.inches(invalid), .pixelsPerInch(invalid)] {
                profile.size = setting
                XCTAssertNil(profile.physicalSize)
                XCTAssertNotNil(profile.problem)
            }
        }
        profile.size = .inches(27)
        var draft = VirtualDraft(profile)
        draft.setUnit(.ppi)
        let converted = try XCTUnwrap(draft.preview.physicalSize)
        XCTAssertEqual(converted.inches, 27, accuracy: 0.0001)
        draft.setUnit(.inches)
        draft.amount = "24,5"
        XCTAssertEqual(draft.preview.size, .inches(24.5))
        draft.amount = ""
        XCTAssertNotNil(draft.preview.problem)
    }

    func testCustomScaleRangeDeduplicatesPrimaryAndManualModes() throws {
        var profile = VirtualProfile(id: 7, name: "大屏")
        profile.refreshRate = 59.94
        profile.scaleRange = VirtualScaleRange(start: 50, end: 150, step: 25)
        profile.customModes = [VirtualMode(width: 1440, height: 810, refreshRate: 59.94)]
        profile.size = .inches(31.5)
        XCTAssertNil(profile.problem)
        XCTAssertEqual(profile.automaticModes.map(\.width), [2880, 2400, 960])
        XCTAssertTrue(profile.modes.allSatisfy { $0.refreshRate == 59.94 })
        XCTAssertEqual(Set(profile.modes).count, profile.modes.count)
        let encoded = try JSONEncoder().encode(profile)
        XCTAssertEqual(try JSONDecoder().decode(VirtualProfile.self, from: encoded), profile)
        profile.includeScaledModes = false
        XCTAssertEqual(profile.modes.count, 2)
    }

    func testCustomRangeRejectsOversizedRequestsBeforeIteration() {
        var profile = VirtualProfile(id: 9, name: "极值")
        for range in [VirtualScaleRange(start: 125, end: 50, step: 20),
                      VirtualScaleRange(start: 1, end: 100, step: 0),
                      VirtualScaleRange(start: 1, end: .max, step: 1),
                      VirtualScaleRange(start: 1, end: 65, step: 1)] {
            profile.scaleRange = range
            XCTAssertNotNil(profile.problem)
            XCTAssertTrue(profile.automaticModes.isEmpty)
        }
        XCTAssertEqual(try? VirtualScaleRange(start: 1, end: 64, step: 1).values(for: 100).get().count, 64)
        let extreme = VirtualScaleRange(start: .max, end: .max, step: .max)
        let huge = VirtualMode(width: .max, height: .max, refreshRate: 60)
        XCTAssertTrue(huge.scaled(in: extreme).isEmpty)
        profile.scaleRange = VirtualScaleRange(start: 5, end: 505, step: 100)
        XCTAssertEqual(profile.automaticModes.map(\.width), [7776, 5856, 3936, 2016])
    }

    func testRotatingAllModesPreservesPhysicalDiagonalAndRate() throws {
        var profile = VirtualProfile(id: 15, name: "方向")
        profile.size = .pixelsPerInch(200)
        profile.scaleRange = VirtualScaleRange(start: 60, end: 135, step: 15)
        profile.customModes = [VirtualMode(width: 1600, height: 900, refreshRate: 120)]
        let original = try XCTUnwrap(profile.physicalSize)
        var draft = VirtualDraft(profile)
        draft.rotate()
        XCTAssertEqual(draft.preview.modes, profile.modes.map {
            VirtualMode(width: $0.height, height: $0.width, refreshRate: $0.refreshRate)
        })
        let rotated = try XCTUnwrap(draft.preview.physicalSize)
        XCTAssertEqual(rotated.inches, original.inches, accuracy: 0.0001)
        XCTAssertEqual(rotated.millimeters.width, original.millimeters.height)
        draft.rotate()
        XCTAssertEqual(draft.preview, profile)
        draft.setPrimary(width: 1080, height: 1920)
        XCTAssertEqual(draft.preview.customModes.first?.width, 900)
        draft.setPrimary(width: 720, height: 1280)
        XCTAssertEqual(draft.preview.customModes.first?.width, 900)
        draft.additions[0].width = ""
        draft.rotate()
        XCTAssertEqual(draft.additions[0].height, "")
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
        XCTAssertFalse(profile.link.configured)
        XCTAssertNil(profile.scaleRange)
        XCTAssertEqual(profile.size, .automatic)
        XCTAssertEqual(profile.physicalSize?.millimeters,
                       CGSize(width: 1920.0 * 25.4 / 110, height: 1080.0 * 25.4 / 110))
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
