/**
 * [INPUT]: 合成桌面、独立偏好域和苹果快捷指令的动作参数。
 * [OUTPUT]: 验证名称匹配、重连、重复设备、失效预设和权限声明。按需实机只读检查。
 * [POS]: 调色自动化回归。写入测试仅接触隔离的预设文件，不向屏幕写入。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppIntents
import XCTest
@testable import MacBento

final class ColorIntentTests: XCTestCase {
    private let uuid = UUID().uuidString
    private func screen(_ id: UInt32, uuid: String? = nil) -> DisplayInfo {
        let mode = DisplayMode(width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, milliHz: 60_000)
        return DisplayInfo(id: id, uuid: uuid ?? self.uuid, name: "Studio", builtIn: false, primary: id == 1,
                           current: mode, modes: [mode])
    }

    private func storage() throws -> UserDefaults {
        let suite = "MacBento.ColorIntentTests." + UUID().uuidString
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    @MainActor func testPresetResolvesByOriginalScreenAndCurrentName() throws {
        let prefs = try storage()
        let store = ColorPresetStore(displayUUID: uuid, defaults: prefs)
        let prior = try ColorPreset(name: "Read / 阅读", values: .init(brightness: 0.7))
        _ = try store.save(prior)
        let saved = try XCTUnwrap(ShortcutColorPreset.choices([screen(1)], defaults: prefs).first)
        XCTAssertTrue(saved.matches("STUDIO 阅读"))
        XCTAssertFalse(saved.matches("Work"))
        let new = try ColorPreset(name: "read / 阅读", values: .init(brightness: 0.5))
        _ = try store.save(new, replacing: prior)
        let current = screen(7)
        let other = screen(1, uuid: UUID().uuidString)
        let (display, values) = try saved.resolve(in: [other, current], defaults: prefs)
        XCTAssertEqual(display.id, current.id)
        XCTAssertEqual(values, new.values)
        XCTAssertEqual(ShortcutColorPreset.choices([current], defaults: prefs).first?.id, saved.id)
        XCTAssertThrowsError(try saved.resolve(in: [other], defaults: prefs))
        XCTAssertThrowsError(try saved.resolve(in: [screen(1), screen(2)], defaults: prefs))
        _ = try store.remove(new)
        XCTAssertThrowsError(try saved.resolve(in: [current], defaults: prefs))
    }

    func testNamesDoNotCollideAcrossDisplaysAndBrokenRecordsAreIsolated() throws {
        let prefs = try storage()
        let other = screen(2, uuid: UUID().uuidString)
        let all = [screen(1), other]
        for screen in all {
            _ = try ColorPresetStore(displayUUID: screen.uuid, defaults: prefs)
                .save(ColorPreset(name: "阅读", values: .init()))
        }
        let choices = ShortcutColorPreset.choices(all, defaults: prefs)
        XCTAssertEqual(Set(choices.map(\.id)).count, 2)
        XCTAssertEqual(ShortcutColorPreset.choices(all + [screen(3)], defaults: prefs).map(\.display.id), [other.uuid])
        prefs.set(Data([0]), forKey: ColorPresetStore(displayUUID: uuid, defaults: prefs).key)
        XCTAssertEqual(ShortcutColorPreset.choices(all, defaults: prefs).map(\.display.id), [other.uuid])
    }

    func testAllColorWritesRequireAuthentication() {
        XCTAssertEqual(SetSoftwareBrightnessIntent.authenticationPolicy, .requiresAuthentication)
        XCTAssertEqual(SetToneEnabledIntent.authenticationPolicy, .requiresAuthentication)
        XCTAssertEqual(ApplyColorPresetIntent.authenticationPolicy, .requiresAuthentication)
        XCTAssertEqual(UndoColorPresetIntent.authenticationPolicy, .requiresAuthentication)
    }

    @MainActor func testSoftwareBrightnessRejectsOutOfRangeBeforeResolvingScreen() async {
        for value in [-0.1, 100.1] {
            let action = SetSoftwareBrightnessIntent()
            action.display = ShortcutDisplay(screen(1))
            action.percent = value
            do {
                _ = try await action.perform()
                XCTFail()
            } catch { XCTAssertEqual(error as? HardwareError, .range) }
        }
    }

    @MainActor func testReadOnlySoftwareSettingsOnAwakeInternalDisplay() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["MACBENTO_TEST_AWAKE_LID"] == "1",
                          "仅在合盖且内屏清醒时核对软件读数。")
        let current = try XCTUnwrap(DisplayCatalog.screens(includeModes: false).first(where: \.builtIn))
        let brightness = ReadSoftwareBrightnessIntent()
        brightness.display = ShortcutDisplay(current)
        let tone = ReadToneEnabledIntent()
        tone.display = brightness.display
        let first = try await brightness.perform()
        let second = try await tone.perform()
        XCTAssertEqual(first.value, ColorController.shared.brightness(for: current.id) * 100)
        XCTAssertEqual(second.value, !ColorController.shared.isSuspended(for: current.id))
    }
}
