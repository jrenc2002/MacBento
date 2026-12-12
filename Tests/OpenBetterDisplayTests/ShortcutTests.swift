/**
 * [INPUT]: 模拟桌面、背光读写、Carbon 键码与系统快捷键记录。
 * [OUTPUT]: 验证内建屏目标、背光连按合并、按键冲突与持久化。
 * [POS]: 隔离验证快捷键规则，测试期间不注册全局事件或修改登录项。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import Carbon.HIToolbox
import XCTest
@testable import OpenBetterDisplay

final class ShortcutTests: XCTestCase {
    private func screen(_ id: CGDirectDisplayID, builtIn: Bool) -> DisplayInfo {
        let mode = DisplayMode(width: 1440, height: 900, pixelWidth: 2880, pixelHeight: 1800, milliHz: 60_000)
        return DisplayInfo(id: id, uuid: "fixture-\(id)", name: "Test", builtIn: builtIn, primary: !builtIn,
                           current: mode, modes: [mode])
    }

    @MainActor
    func testDedicatedPanelHotkeysNeverFallBackToExternalDisplays() {
        let other = screen(3, builtIn: false)
        let displays = [other, screen(1, builtIn: true)]
        XCTAssertEqual(BacklightKeys.target(.panelDown, screens: displays, pointer: 3)?.id, 1)
        XCTAssertEqual(BacklightKeys.target(.backlightUp, screens: displays, pointer: 3)?.id, 3)
        XCTAssertNil(BacklightKeys.target(.backlightUp, screens: displays, pointer: nil))
        XCTAssertNil(BacklightKeys.target(.panelUp, screens: [other], pointer: 3))
        XCTAssertNil(BacklightKeys.target(.dimmer, screens: displays, pointer: 3))
    }

    @MainActor
    func testBacklightBurstCoalescesAndPreservesDirectionAtMaximum() async throws {
        let keys = BacklightKeys()
        let panel = screen(1, builtIn: true)
        var writes = [Double]()
        func enqueue(_ up: Bool) async throws {
            let next = try await keys.adjust(panel, up: up, read: {
                XCTFail("重复读取背光")
                return 0
            }, write: { _ in XCTFail("并发写入背光") })
            XCTAssertNil(next)
        }
        let result = try await keys.adjust(panel, up: true) {
            try await enqueue(true)
            try await enqueue(false)
            return 0.99
        } write: { value in
            writes.append(value)
            if writes.count == 1 {
                try await enqueue(false)
                try await enqueue(false)
            }
        }
        XCTAssertEqual(writes, [0.9375, 0.8125])
        XCTAssertEqual(result, 0.8125)
    }

    @MainActor
    func testReadFailureClearsQueuedChanges() async throws {
        let panel = screen(1, builtIn: true)
        let keys = BacklightKeys()
        do {
            _ = try await keys.adjust(panel, up: true, read: { throw HardwareError.noDevice },
                                     write: { _ in XCTFail("读取失败后不应写入") })
            XCTFail("应报告设备离线")
        } catch let error as HardwareError {
            XCTAssertEqual(error, .noDevice)
        }
        let result = try await keys.adjust(panel, up: false, read: { 0.02 }, write: { XCTAssertEqual($0, 0) })
        XCTAssertEqual(result, 0)
    }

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
