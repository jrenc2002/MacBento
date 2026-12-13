/**
 * [INPUT]: 合成带系统标志的桌面、独立偏好域与内存中的模式切换。
 * [OUTPUT]: 验证原生尺寸、默认模式、五个手动收藏位、右键分配、离线标签和连续两次保留后的往返。
 * [POS]: 验证从按键到试用的选择边界。无真实桌面写入，不注册系统按键。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import IOKit.graphics
import XCTest
@testable import MacBento

final class ModeShortcutTests: XCTestCase {
    private let desktop = DisplayMode(width: 1710, height: 1107, pixelWidth: 3420, pixelHeight: 2214, milliHz: 60_000)
    private let native = DisplayMode(width: 2880, height: 1864, pixelWidth: 2880, pixelHeight: 1864, milliHz: 60_000)
    private let half = DisplayMode(width: 1440, height: 932, pixelWidth: 2880, pixelHeight: 1864, milliHz: 60_000)
    private let fast = DisplayMode(width: 1440, height: 932, pixelWidth: 2880, pixelHeight: 1864, milliHz: 120_000)
    private let cropped = DisplayMode(width: 1440, height: 900, pixelWidth: 2880, pixelHeight: 1800, milliHz: 60_000)

    private func panel(_ current: DisplayMode, uuid: String = "fixture",
                       modes: [DisplayMode]? = nil, flags: ScaleReference? = nil) -> DisplayInfo {
        var reference = ScaleReference()
        reference.record(desktop, flags: UInt32(kDisplayModeDefaultFlag))
        for mode in [native, half, fast] {
            reference.record(mode, flags: UInt32(kDisplayModeNativeFlag))
        }
        return DisplayInfo(id: 42, uuid: uuid, name: "示例", builtIn: true, primary: true,
                           current: current, modes: modes ?? [cropped, half, fast, desktop, native],
                           scaleReference: flags ?? reference)
    }

    private func resolve(_ action: ShortcutAction, on display: DisplayInfo, saved: Set<String> = [],
                         defaults: UserDefaults = .standard, previous: DisplayMode? = nil) -> DisplayMode? {
        let result = ScreenShortcut.resolve(action, screens: [display], pointer: display.id,
                                            favorites: [display.uuid: saved], defaults: defaults,
                                            previous: { _ in previous })
        guard case let .preview(screen, next) = result else { return nil }
        XCTAssertEqual(display.uuid, screen.uuid)
        return next
    }

    func testNativeAndDefaultModesRequireBothAxesAndChooseClosestRate() {
        XCTAssertEqual(resolve(.nativeMode, on: panel(desktop)), native)
        XCTAssertEqual(resolve(.nativeHiDPI, on: panel(desktop)), half)
        XCTAssertEqual(resolve(.defaultMode, on: panel(half)), desktop)
        XCTAssertNil(resolve(.defaultMode, on: panel(desktop)))
        XCTAssertNil(resolve(.nativeHiDPI, on: panel(desktop, modes: [cropped, desktop])))
        XCTAssertNil(resolve(.nativeMode, on: panel(desktop, flags: ScaleReference())))
    }

    func testConflictingHeightDoesNotUseSimilarAspectOrLargestChoice() {
        var flags = ScaleReference()
        for mode in [half, cropped, half] {
            flags.record(mode, flags: UInt32(kDisplayModeNativeFlag | kDisplayModeDefaultFlag))
        }
        let screen = panel(desktop, flags: flags)
        XCTAssertEqual(flags.nativeWidth, 2880)
        XCTAssertNil(resolve(.nativeMode, on: screen))
        XCTAssertNil(resolve(.nativeHiDPI, on: screen))
        XCTAssertNil(resolve(.defaultMode, on: screen))
    }

    func testAssignFromBrowserStarsExactModeAndKeepsReplacedStar() throws {
        let suite = "MacBento.test." + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { prefs.removePersistentDomain(forName: suite) }
        let screen = panel(desktop)
        let slots = ModeSlots(uuid: screen.uuid, defaults: prefs)
        XCTAssertNil(slots.assign(fast, to: 0, on: screen))
        XCTAssertNil(slots.assign(fast, to: 2, on: panel(desktop, uuid: "other")))
        XCTAssertNil(slots.assign(fast, to: 2, on: panel(desktop, modes: [half, desktop])))
        XCTAssertTrue(prefs.persistentDomain(forName: suite)?.isEmpty ?? true)
        XCTAssertEqual(slots.assign(half, to: 2, on: screen), [half.id])
        XCTAssertEqual(slots.assign(fast, to: 2, on: screen), [half.id, fast.id])
        XCTAssertEqual(slots.assign(fast, to: 3, on: screen), [half.id, fast.id])
        XCTAssertEqual(slots[2], fast.id)
        slots[2] = nil
        XCTAssertEqual(slots[3], fast.id)
        XCTAssertEqual(Set(prefs.stringArray(forKey: screen.favoriteKey) ?? []), [half.id, fast.id])
        XCTAssertEqual(slots.toggle(fast.id, on: screen), [half.id])
        XCTAssertNil(slots[3])
        XCTAssertEqual(prefs.stringArray(forKey: screen.favoriteKey), [half.id])
    }

    func testMissingSlotKeepsItsLabelWithoutInventingAReplacement() {
        for mode in [half, fast, desktop, native,
                     DisplayMode(width: 720, height: 1280, pixelWidth: 720, pixelHeight: 1280, milliHz: 0)] {
            XCTAssertEqual(ModeSlots.savedMode(mode.id), mode)
        }
        for id in ["", "8x8", "00x2-4x4-1", "1x1-1x1-1-extra", "1x1-1x1--1", "1x1-1x1-99999999999999999999"] {
            XCTAssertNil(ModeSlots.savedMode(id))
        }
        XCTAssertEqual(ScreenShortcut.systemMode(.defaultMode, on: panel(desktop)), desktop)
        XCTAssertEqual(ScreenShortcut.systemMode(.nativeMode, on: panel(desktop)), native)
        XCTAssertEqual(ScreenShortcut.systemMode(.nativeHiDPI, on: panel(desktop)), half)
        XCTAssertNil(ScreenShortcut.systemMode(.nativeMode, on: panel(desktop, modes: [cropped, desktop])))
        XCTAssertNil(ScreenShortcut.systemMode(.largerText, on: panel(desktop)))
    }

    func testFiveSlotsUseFullModeAndDisplayIdentity() throws {
        let suite = "MacBento.test." + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { prefs.removePersistentDomain(forName: suite) }
        let display = panel(desktop)
        let saved: Set<String> = [fast.id, half.id]
        let keys = ShortcutAction.allCases.filter { $0.modeSlot != nil }
        XCTAssertEqual(keys.compactMap(\.modeSlot), [1, 2, 3, 4, 5])
        let slots = ModeSlots(uuid: display.uuid, defaults: prefs)
        for key in keys {
            let slot = try XCTUnwrap(key.modeSlot)
            XCTAssertTrue(key.title.contains(String(slot)))
            XCTAssertNil(resolve(key, on: display, saved: saved, defaults: prefs))
            slots[slot] = fast.id
            XCTAssertEqual(resolve(key, on: display, saved: saved, defaults: prefs), fast)
            XCTAssertNil(resolve(key, on: panel(desktop, uuid: "other"), saved: saved, defaults: prefs))
            XCTAssertNil(resolve(key, on: panel(desktop, modes: [half, desktop]), saved: saved, defaults: prefs))
            XCTAssertNil(resolve(key, on: display, saved: [half.id], defaults: prefs))
        }
        slots[2] = half.id
        slots.remove(fast.id)
        XCTAssertEqual(slots[2], half.id)
        XCTAssertNil(slots[1])
        XCTAssertNil(slots[5])
        slots[2] = nil
        XCTAssertTrue(prefs.persistentDomain(forName: suite)?.isEmpty ?? true)
    }

    func testPreviousModeRequiresAnAvailableAlternativeAndUniqueDisplay() {
        let screen = panel(desktop)
        XCTAssertNil(resolve(.lastMode, on: screen))
        XCTAssertNil(resolve(.lastMode, on: screen, previous: desktop))
        XCTAssertEqual(resolve(.lastMode, on: screen, previous: native), native)
        XCTAssertNil(resolve(.lastMode, on: panel(desktop, modes: [desktop]), previous: native))
        let duplicate = DisplayInfo(id: 43, uuid: screen.uuid, name: "另一台", builtIn: false, primary: false,
                                    current: desktop, modes: [desktop, half])
        guard case .unavailable = ScreenShortcut.resolve(.nativeMode, screens: [screen, duplicate],
                                                         pointer: screen.id, favorites: [:])
        else { return XCTFail("身份重复时不能用收藏或历史记录选择模式") }
    }

    @MainActor func testOnlyKeptManualTrialsAdvanceThePair() throws {
        let suite = "MacBento.test." + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { prefs.removePersistentDomain(forName: suite) }
        var actual = desktop
        let trial = ModeTrial(defaults: prefs) { screen, mode in
            ModeSwitch(read: { actual }, apply: { actual = mode; return true },
                       undo: { actual = screen.current; return true })
        }
        trial.preview(half, on: panel(desktop))
        trial.revert()
        XCTAssertNil(trial.previous(on: panel(desktop)))
        trial.preview(half, on: panel(desktop))
        trial.keep()
        XCTAssertEqual(trial.previous(on: panel(half)), desktop)
        XCTAssertNil(trial.previous(on: panel(half, uuid: "other")))
        XCTAssertNil(trial.previous(on: panel(cropped)))
        trial.preview(native, on: panel(half))
        trial.keep(at: .now.advanced(by: .seconds(16)))
        XCTAssertEqual(actual, half)
        XCTAssertEqual(trial.previous(on: panel(half)), desktop)
        trial.preview(desktop, on: panel(half))
        trial.keep()
        XCTAssertEqual(trial.previous(on: panel(desktop)), half)
    }
}
