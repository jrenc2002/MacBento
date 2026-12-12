/**
 * [INPUT]: 合成桌面模式、隔离偏好和可替换的显示器读写闭包。
 * [OUTPUT]: 验证模式保护的精确选择、逐屏保存、超时确认与失败回退。
 * [POS]: 离线验证避免接触实体屏。临时虚拟屏转交 LiveVirtualTests。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class ModeProtectionTests: XCTestCase {
    let a = DisplayMode(width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, milliHz: 60000)
    let b = DisplayMode(width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, milliHz: 59940)
    let c = DisplayMode(width: 1024, height: 576, pixelWidth: 2048, pixelHeight: 1152, milliHz: 60000)
    let d = DisplayMode(width: 1024, height: 576, pixelWidth: 2048, pixelHeight: 1152, milliHz: 59940)

    private func screen(_ modes: [DisplayMode], uuid: String = "one") -> DisplayInfo {
        DisplayInfo(id: 101, uuid: uuid, name: "Monitor", builtIn: false, primary: false,
                    current: a, modes: modes)
    }

    private func preferences() -> ModePreferences {
        let suite = "MacBento.test." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return ModePreferences(defaults: defaults)
    }

    func testIndependentProtectionPreservesTheOtherProperty() {
        let desktop = screen([a,b,c,d])
        XCTAssertNil(ModeProtection().target(on: desktop))
        XCTAssertNil(ModeProtection(resolution: b).target(on: desktop))
        XCTAssertEqual(ModeProtection(resolution: d).target(on: desktop), c)
        XCTAssertEqual(ModeProtection(milliHz: d.milliHz).target(on: desktop), b)
        XCTAssertEqual(ModeProtection(resolution: c, milliHz: b.milliHz).target(on: desktop), d)
    }

    func testNeverSubstitutesOtherPixelsRateOrDensity() {
        let low = DisplayMode(width: 1024, height: 576, pixelWidth: 1024, pixelHeight: 576, milliHz: 60000)
        let other = DisplayMode(width: 1024, height: 576, pixelWidth: 3072, pixelHeight: 1728, milliHz: 60000)
        XCTAssertNil(ModeProtection(resolution: c).target(on: screen([a,low,other,d])))
        XCTAssertNil(ModeProtection(milliHz: 59940).target(on: screen([a,d])))
        XCTAssertNil(ModeProtection(milliHz: 0).target(on: screen([a,b])))
        let auto = DisplayMode(width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, milliHz: 0)
        XCTAssertEqual(ModeProtection(milliHz: 0).target(on: screen([auto,b])), auto)
    }

    func testUnprotectedRateMustNotShowAnUnavailableResolution() {
        let saved = ModeProtection(resolution: b)
        // 仅刷新率从 59.94 变到 60 Hz。界面不能误报分辨率不可用。
        XCTAssertEqual(saved.updating(a), saved)
        XCTAssertNil(saved.target(on: screen([a])))
    }

    private final class Device {
        var current: DisplayMode?
        var writes = 0
        var accepts = true

        func prepare(_ screen: DisplayInfo, _ target: DisplayMode) -> ModeSwitch {
            ModeSwitch(read: { self.current }, apply: {
                self.writes += 1
                guard self.accepts else { return false }
                self.current = target
                return true
            }, undo: {
                self.writes += 1
                self.current = screen.current
                return true
            })
        }
    }

    @MainActor func testLateKeepWhenCountdownHasNotUpdated() async throws {
        let prefs = preferences()
        let device = Device()
        device.current = a
        let trial = ModeTrial(defaults: prefs.defaults, prepare: device.prepare)
        let rule = ModeProtection(milliHz: b.milliHz)
        prefs["one"] = rule
        trial.preview(b, on: screen([a,b]), restoring: rule)
        XCTAssertEqual(trial.remaining, 15)
        trial.keep(at: .now.advanced(by: .seconds(15)))
        XCTAssertFalse(trial.pending)
        XCTAssertEqual(device.current, a)
        XCTAssertFalse(prefs.enabled)
    }

    @MainActor func testLaunchAndOptionBypass() async {
        let prefs = preferences()
        let trial = ModeTrial(defaults: prefs.defaults)
        XCTAssertFalse(Workspace.needsLaunch(menuOnly: true, defaults: prefs.defaults))
        prefs["one"] = .init(resolution: a)
        prefs["two"] = .init(milliHz: b.milliHz)
        XCTAssertTrue(Workspace.needsLaunch(menuOnly: true, defaults: prefs.defaults))
        ModeRecovery(trial: trial).start(bypass: true)
        XCTAssertFalse(Workspace.needsLaunch(menuOnly: true, defaults: prefs.defaults))
    }

    @MainActor func testManualPreviewUpdatesOnlyAfterConfirmation() async {
        let device = Device()
        device.current = a
        let prefs = preferences()
        let trial = ModeTrial(defaults: prefs.defaults, prepare: device.prepare)
        prefs["one"] = .init(milliHz: a.milliHz)
        trial.preview(d, on: screen([a,d]))
        XCTAssertTrue(trial.pending)
        XCTAssertFalse(trial.automatic)
        XCTAssertEqual(prefs["one"], .init(milliHz: a.milliHz))
        trial.revert()
        XCTAssertEqual(prefs["one"], .init(milliHz: a.milliHz))
        XCTAssertEqual(device.current, a)
        trial.preview(d, on: screen([a,d]))
        trial.keep()
        XCTAssertEqual(prefs["one"], .init(milliHz: d.milliHz))
        XCTAssertEqual(device.current, d)
        XCTAssertFalse(trial.pending)
    }

    @MainActor func testAutomaticPreviewSuspendsRuleUntilVerified() async {
        let device = Device()
        device.current = a
        let prefs = preferences()
        let trial = ModeTrial(defaults: prefs.defaults, prepare: device.prepare)
        let rule = ModeProtection(resolution: d, milliHz: d.milliHz)
        prefs["one"] = rule
        prefs["two"] = .init(resolution: c)
        trial.preview(d, on: screen([a,d]), restoring: rule)
        XCTAssertTrue(trial.automatic)
        XCTAssertEqual(trial.remaining, 15)
        XCTAssertFalse(prefs["one"].enabled)
        trial.preview(b, on: screen([a,b]))
        XCTAssertEqual(device.writes, 1)
        trial.keep()
        XCTAssertFalse(trial.automatic)
        XCTAssertEqual(device.current, d)
        XCTAssertEqual(prefs["one"], rule)
        device.current = a
        trial.preview(d, on: screen([a,d]), restoring: rule)
        trial.revert()
        XCTAssertFalse(prefs["one"].enabled)
        XCTAssertEqual(prefs["two"], .init(resolution: c))
        XCTAssertEqual(device.current, a)
    }

    @MainActor func testNeverRestoresOverReplacementOrAnotherSelection() async {
        let device = Device()
        let prefs = preferences()
        let trial = ModeTrial(defaults: prefs.defaults, prepare: device.prepare)
        let rule = ModeProtection(milliHz: b.milliHz)
        for replacement: DisplayMode? in [nil, d] {
            device.current = a
            device.writes = 0
            prefs["one"] = rule
            trial.preview(b, on: screen([a,b]), restoring: rule)
            device.current = replacement
            trial.keep()
            XCTAssertFalse(trial.pending)
            XCTAssertFalse(prefs.enabled)
            XCTAssertEqual(device.current, replacement)
            XCTAssertEqual(device.writes, 1)
            XCTAssertNotNil(trial.error)
        }
    }

    @MainActor func testStaleSnapshotOrRuleNeverWritesAndRejectionDisablesProtection() async {
        let device = Device()
        device.current = c
        let prefs = preferences()
        let trial = ModeTrial(defaults: prefs.defaults, prepare: device.prepare)
        let rule = ModeProtection(milliHz: b.milliHz)
        prefs["one"] = rule
        trial.preview(b, on: screen([a,b]), restoring: rule)
        device.current = a
        trial.preview(b, on: screen([a,b]), restoring: ModeProtection(resolution: c))
        trial.preview(d, on: screen([a,b]), restoring: rule)
        XCTAssertTrue(prefs.enabled)
        XCTAssertEqual(device.writes, 0)
        device.accepts = false
        trial.preview(b, on: screen([a,b]), restoring: rule)
        XCTAssertFalse(trial.pending)
        XCTAssertFalse(prefs.enabled)
        XCTAssertNotNil(trial.error)
        XCTAssertEqual(device.writes, 1)
    }

    func testOnlyEnabledPropertiesFollowAcceptedModes() {
        let prefs = preferences()
        XCTAssertFalse(prefs.enabled)
        prefs.accept(c, for: "one")
        XCTAssertFalse(prefs.enabled)
        prefs["one"] = ModeProtection(resolution: a)
        prefs["two"] = ModeProtection(milliHz: a.milliHz)
        prefs.accept(d, for: "one")
        XCTAssertEqual(prefs["one"], ModeProtection(resolution: d))
        XCTAssertEqual(prefs["two"], ModeProtection(milliHz: a.milliHz))
        prefs.accept(d, for: "two")
        XCTAssertEqual(prefs["two"], ModeProtection(milliHz: d.milliHz))
        prefs["one"] = .init()
        XCTAssertTrue(prefs.enabled)
        prefs["two"] = .init()
        XCTAssertFalse(prefs.enabled)
    }
}
