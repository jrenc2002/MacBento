/**
 * [INPUT]: AppKit 修饰键、Carbon 键码、模拟的系统快捷键记录。
 * [OUTPUT]: 验证按键归一化、冲突判定和保存后的动作映射。
 * [POS]: 隔离验证快捷键规则，测试期间不注册全局事件或修改登录项。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import Carbon.HIToolbox
import XCTest
@testable import OpenBetterDisplay

final class ShortcutTests: XCTestCase {
    func testTypingKeysRequireModifier() {
        for flags: NSEvent.ModifierFlags in [[], .shift, [.capsLock, .numericPad]] {
            XCTAssertFalse(ShortcutKey(code: 0, flags: flags, characters: "a").valid)
        }
        for flags: NSEvent.ModifierFlags in [.command, .control, .option] {
            XCTAssertTrue(ShortcutKey(code: 0, flags: flags, characters: "a").valid)
        }
    }

    func testKeyboardLayoutDoesNotChangePhysicalShortcut() {
        let key = ShortcutKey(code: 0, flags: [.option, .control], characters: "a")
        let other = ShortcutKey(code: 0, flags: [.capsLock, .control, .option], characters: "q")
        XCTAssertEqual(key, other)
        XCTAssertEqual(key.label, "⌃⌥A")
        XCTAssertNotEqual(key, ShortcutKey(code: 0, flags: [.option, .control, .shift], characters: "a"))
    }

    func testOnlyEnabledSystemShortcutConflicts() {
        let key = ShortcutKey(code: UInt16(kVK_UpArrow), flags: [.control, .function], characters: nil)
        XCTAssertEqual(key.label, "⌃↑")
        var row: [String: Any] = [
            kHISymbolicHotKeyCode as String: kVK_UpArrow,
            kHISymbolicHotKeyModifiers as String: controlKey,
            kHISymbolicHotKeyEnabled as String: false
        ]
        XCTAssertFalse(key.conflicts(with: [row]))
        row[kHISymbolicHotKeyEnabled as String] = true
        XCTAssertTrue(key.conflicts(with: [[:], row]))
        row[kHISymbolicHotKeyModifiers as String] = shiftKey | controlKey
        XCTAssertFalse(key.conflicts(with: [row]))
    }

    func testPersistedBindingsRetainActionAndLabel() throws {
        let key = ShortcutKey(code: UInt16(kVK_F12), flags: [.command, .shift], characters: nil)
        let data = try JSONEncoder().encode([ShortcutAction.brighter: key])
        let map = try JSONDecoder().decode([ShortcutAction: ShortcutKey].self, from: data)
        XCTAssertEqual(map[.brighter], key)
        XCTAssertEqual(map[.brighter]?.label, "⇧⌘F12")
        XCTAssertNil(map[.dimmer])
    }
}
