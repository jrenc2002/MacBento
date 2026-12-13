/**
 * [INPUT]: 隔离偏好、合成屏幕能力和手动控制的显示模式读写。只在内存中变更当前值。
 * [OUTPUT]: 验证 HDR 与方向保护独立于模式保护、不可用时跳过、确认前撤下和保留后的更新。
 * [POS]: Advanced 与 Displays 的保护规则回归。不发送真实的屏幕写入。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class AdvancedProtectionTests: XCTestCase {
    private func isolated() throws -> ModePreferences {
        let suite = "MacBento.AdvancedProtectionTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return ModePreferences(defaults: defaults)
    }

    @MainActor func testAppearanceOnlyProtectionLoadsWithoutAResolution() throws {
        let store = try isolated()
        store.defaults.set(["A": Data(#"{"rotation":90,"hdr":false}"#.utf8)], forKey: "display.protectedModes")
        XCTAssertTrue(store.enabled)
        XCTAssertTrue(Workspace.needsLaunch(menuOnly: true, defaults: store.defaults))
        ModeRecovery(trial: ModeTrial(defaults: store.defaults)).start(bypass: true)
        XCTAssertFalse(store.enabled)
    }

    func testOlderRecordsAndUnavailableControls() throws {
        let s = try isolated()
        s.defaults.set(["A": Data(#"{"milliHz":60000}"#.utf8)], forKey: "display.protectedModes")
        XCTAssertEqual(s["A"], ModeProtection(milliHz: 60000))
        let both = ModeProtection(rotation: 270, hdr: false)
        XCTAssertNil(both.nextAppearance(in: .init()))
        XCTAssertNil(both.nextAppearance(in: .init(angle: 90, hdr: true)))
        XCTAssertNil(both.nextAppearance(in: .init(angle: 270, canRotate: true, hdr: false, canSetHDR: true)))
        XCTAssertEqual(both.nextAppearance(in: .init(angle: 90, canRotate: true, hdr: true, canSetHDR: true)), .rotation(270))
        XCTAssertEqual(both.nextAppearance(in: .init(angle: 270, canRotate: true, hdr: true, canSetHDR: true)), .hdr(false))
        XCTAssertEqual(both.nextAppearance(in: .init(angle: 90, hdr: true, canSetHDR: true)), .hdr(false))
        XCTAssertNil(ModeProtection(rotation: 45).nextAppearance(in: .init(angle: 0, canRotate: true)))
        XCTAssertNil(both.nextAppearance(in: .init(angle: -1, canRotate: true)))
    }

    func testSinglePropertySuspensionAndConfirmation() throws {
        let s = try isolated()
        let original = ModeProtection(milliHz: 59940, rotation: 90, hdr: false)
        s["A"] = original
        s["B"] = original
        XCTAssertFalse(s.suspend(.hdr(true), for: "A"))
        XCTAssertFalse(s.suspend(.rotation(270), for: "A"))
        XCTAssertFalse(s.suspend(.connected(false), for: "A"))
        XCTAssertTrue(s.suspend(.hdr(false), for: "A"))
        XCTAssertFalse(s.suspend(.hdr(false), for: "A"))
        XCTAssertEqual(s["A"], ModeProtection(milliHz: 59940, rotation: 90))
        s.acceptAppearance(.hdr(true), for: "A")
        XCTAssertNil(s["A"].hdr)
        s.acceptAppearance(.hdr(false), for: "A", recovering: true)
        XCTAssertEqual(s["A"], original)
        XCTAssertTrue(s.suspend(.rotation(90), for: "A"))
        s["A"].rotation = 180
        s.acceptAppearance(.rotation(90), for: "A", recovering: true)
        XCTAssertEqual(s["A"].rotation, 180)
        XCTAssertEqual(s["B"], original)
    }

    func testOnlyProtectedValuesTrackIntentAndCommandChanges() throws {
        let s = try isolated()
        s["screen"] = .init(rotation: 0, hdr: false)
        s.acceptAppearance(.hdr(true), for: "screen")
        s.acceptAppearance(.rotation(270), for: "screen")
        s.acceptAppearance(.rotation(-90), for: "screen")
        s.acceptAppearance(.hdr(false), for: "other")
        s.acceptAppearance(.reference(2), for: "screen")
        XCTAssertEqual(s["screen"], ModeProtection(rotation: 270, hdr: true))
        XCTAssertFalse(s["other"].enabled)
        s.accept(DisplayMode(width: 720, height: 1280, pixelWidth: 1440, pixelHeight: 2560, milliHz: 60000), for: "screen")
        XCTAssertEqual(s["screen"], ModeProtection(rotation: 270, hdr: true))
    }

    @MainActor func testModeUndoOnlyStopsModeAndConfirmationKeepsNewAppearance() throws {
        let prefs = try isolated()
        let original = DisplayMode(width: 800, height: 600, pixelWidth: 1600, pixelHeight: 1200, milliHz: 60000)
        let next = DisplayMode(width: 800, height: 600, pixelWidth: 1600, pixelHeight: 1200, milliHz: 90000)
        let desk = DisplayInfo(id: 1, uuid: "A", name: "test", builtIn: false, primary: true,
                               current: original, modes: [original, next])
        var mode = original
        let trial = ModeTrial(defaults: prefs.defaults) { _, target in
            ModeSwitch(read: { mode }, apply: { mode = target; return true }, undo: { mode = original; return true })
        }
        let rule = ModeProtection(milliHz: 90000, rotation: 180, hdr: false)
        for keep in [false, true] {
            prefs["A"] = rule
            trial.preview(next, on: desk, restoring: rule)
            XCTAssertTrue(trial.pending)
            XCTAssertEqual(prefs["A"], rule.withoutMode)
            prefs.acceptAppearance(.hdr(true), for: "A")
            if keep { trial.keep() } else { trial.revert() }
            XCTAssertEqual(mode, keep ? next : original)
            XCTAssertEqual(prefs["A"], ModeProtection(milliHz: keep ? 90000 : nil, rotation: 180, hdr: true))
        }
    }
}
