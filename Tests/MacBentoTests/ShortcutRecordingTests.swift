/**
 * [INPUT]: 合成的 Carbon 键码、AppKit 修饰键、系统保留项及旧版按键存档。
 * [OUTPUT]: 验证功能键准入、普通键拒绝、录入控制、媒体键放行及系统与菜单冲突判定。
 * [POS]: Shortcuts 的离线录入回归。只构造值类型，不安装事件监听或注册系统快捷键。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import Carbon.HIToolbox
import XCTest
@testable import MacBento

final class ShortcutRecordingTests: XCTestCase {
    private func key(_ code: Int, flags: NSEvent.ModifierFlags = []) -> ShortcutKey {
        ShortcutKey(code: UInt16(code), flags: flags, characters: nil)
    }

    func testBareFunctionKeysUseTheirPhysicalCodes() {
        let codes = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7,
                     kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12, kVK_F13, kVK_F14,
                     kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20]
        for (index, code) in codes.enumerated() {
            let shortcut = key(code)
            XCTAssertEqual(shortcut.label, "F\(index + 1)")
            XCTAssertTrue(shortcut.valid, "\(shortcut.label) 应允许单独录入")
            XCTAssertEqual(key(code, flags: [.function, .capsLock]), shortcut)
        }
    }

    func testFunctionFlagDoesNotMakeOrdinaryKeysBindable() {
        for code in [kVK_ANSI_A, kVK_ANSI_1, kVK_ANSI_Keypad1, kVK_LeftArrow, kVK_RightArrow,
                     kVK_UpArrow, kVK_DownArrow, kVK_Space, kVK_Tab, kVK_Return, kVK_Home] {
            XCTAssertFalse(key(code).valid)
            XCTAssertFalse(key(code, flags: [.function, .numericPad, .capsLock]).valid)
            XCTAssertFalse(key(code, flags: .shift).valid)
        }
        XCTAssertFalse(ShortcutKey(code: UInt16(kVK_ANSI_A), flags: [], characters: "F1").valid)
    }

    func testBareEditingKeysNeverBecomeBindings() {
        XCTAssertEqual(key(kVK_Escape).recordingAction, .cancel)
        XCTAssertEqual(key(kVK_Delete).recordingAction, .clear)
        XCTAssertEqual(key(kVK_ForwardDelete, flags: [.function, .capsLock]).recordingAction, .clear)
        for code in [kVK_Escape, kVK_Delete, kVK_ForwardDelete] {
            XCTAssertFalse(key(code).valid)
            XCTAssertTrue(key(code, flags: .option).valid)
            XCTAssertEqual(key(code, flags: .option).recordingAction, .bind)
            XCTAssertEqual(key(code, flags: .shift).recordingAction, .reject)
        }
    }

    func testTabLeavesTheRecorderAndKeepsKeyboardNavigation() {
        XCTAssertEqual(key(kVK_Tab).recordingAction, .passThrough)
        XCTAssertEqual(key(kVK_Tab, flags: .shift).recordingAction, .passThrough)
        XCTAssertEqual(key(kVK_Tab, flags: .option).recordingAction, .bind)
        XCTAssertEqual(key(kVK_F9).recordingAction, .bind)
        XCTAssertEqual(key(kVK_ANSI_1).recordingAction, .reject)
    }

    func testMediaKeysAreNotFunctionKeys() {
        for code in [kVK_VolumeUp, kVK_VolumeDown, kVK_Mute] {
            for flags: NSEvent.ModifierFlags in [[], .function, .option] {
                let media = key(code, flags: flags)
                XCTAssertFalse(media.valid)
                XCTAssertEqual(media.recordingAction, .passThrough)
            }
        }
    }

    func testAppKitFunctionKeyMenuEquivalentsMatchPhysicalKeys() {
        XCTAssertTrue(key(kVK_F1).conflicts(withMenuKey: "\u{F704}", flags: .function))
        XCTAssertTrue(key(kVK_F20).conflicts(withMenuKey: "\u{F717}", flags: []))
        XCTAssertFalse(key(kVK_F1).conflicts(withMenuKey: "\u{F705}", flags: []))
        XCTAssertFalse(key(kVK_F1).conflicts(withMenuKey: "\u{F704}", flags: .command))
        let letter = ShortcutKey(code: UInt16(kVK_ANSI_C), flags: .command, characters: "c")
        XCTAssertTrue(letter.conflicts(withMenuKey: "c", flags: .command))
        XCTAssertFalse(letter.conflicts(withMenuKey: "c", flags: .option))
    }

    func testEnabledSystemFunctionKeyStillConflicts() {
        var shortcut: [String: Any] = [
            kHISymbolicHotKeyCode as String: kVK_F11,
            kHISymbolicHotKeyModifiers as String: 0,
            kHISymbolicHotKeyEnabled as String: true
        ]
        XCTAssertTrue(key(kVK_F11, flags: .function).conflicts(with: [shortcut]))
        XCTAssertFalse(key(kVK_F11, flags: .command).conflicts(with: [shortcut]))
        shortcut[kHISymbolicHotKeyEnabled as String] = false
        XCTAssertFalse(key(kVK_F11).conflicts(with: [shortcut]))
    }

    func testLegacyModifiedFunctionKeyAndNewUnmodifiedKeyStayDistinct() throws {
        let data = Data(#"{"code":111,"modifiers":256,"keyName":"F12"}"#.utf8)
        let existing = try JSONDecoder().decode(ShortcutKey.self, from: data)
        let plain = key(kVK_F12)
        XCTAssertEqual(existing, key(kVK_F12, flags: .command))
        XCTAssertEqual(existing.label, "⌘F12")
        XCTAssertNotEqual(existing, plain)
        XCTAssertEqual(try JSONDecoder().decode(ShortcutKey.self, from: JSONEncoder().encode(plain)), plain)
    }
}
