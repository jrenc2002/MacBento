/**
 * [INPUT]: 合成桌面模式、隔离偏好和可替换的显示器读写闭包。
 * [OUTPUT]: 验证模式保护的精确选择、逐屏保存、用户确认与失败回退。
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
