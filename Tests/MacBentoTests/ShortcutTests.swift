/**
 * [INPUT]: 模拟多屏桌面、收藏、刷新率、背光读写、Carbon 键码与系统快捷键记录。
 * [OUTPUT]: 验证亮度选屏、焦点查询、指针屏模式、睡眠、混合步长连按、组合量程隔离与旧绑定兼容性。
 * [POS]: 隔离验证快捷键规则，测试期间不注册全局事件或修改登录项。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import Carbon.HIToolbox
import XCTest
@testable import MacBento

final class ShortcutTests: XCTestCase {
    private func mode(_ width: Int, scale: Int = 2, rate: Int = 60_000) -> DisplayMode {
        let height = width * 9 / 16
        return DisplayMode(width: width, height: height, pixelWidth: width * scale,
                           pixelHeight: height * scale, milliHz: rate)
    }

    private func preview(_ action: ShortcutAction, current: DisplayMode, modes: [DisplayMode],
                         saved: [String] = []) -> DisplayMode? {
        let panel = DisplayInfo(id: 4, uuid: "panel", name: "Test", builtIn: true, primary: false,
                                current: current, modes: modes)
        let other = screen(3, builtIn: false)
        let result = ScreenShortcut.resolve(action, screens: [other, panel], pointer: panel.id,
                                            favorites: [panel.uuid: Set(saved), other.uuid: Set(modes.map(\.id))])
        guard case let .preview(target, next) = result else { return nil }
        XCTAssertEqual(target.uuid, panel.uuid)
        return next
    }

    func testFavoriteCycleUsesOnlyAvailableModesForThePointerScreen() {
        let first = mode(1280), middle = mode(1600), last = mode(1920, rate: 120_000)
        let modes = [first, middle, mode(1920), last]
        let saved = [last.id, "offline", first.id]
        XCTAssertEqual(preview(.nextFavorite, current: middle, modes: modes, saved: saved), last)
        XCTAssertEqual(preview(.previousFavorite, current: middle, modes: modes, saved: saved), first)
        XCTAssertEqual(preview(.previousFavorite, current: first, modes: modes, saved: saved), last)
        XCTAssertEqual(preview(.nextFavorite, current: last, modes: modes, saved: saved), first)
        XCTAssertNil(preview(.nextFavorite, current: first, modes: modes, saved: ["offline", first.id]))
        XCTAssertNil(preview(.previousFavorite, current: middle, modes: modes))
    }

    func testHiDPIPreservesLogicalSizeAndFindsNearestRate() {
        let normal = mode(1920, scale: 1), retina = mode(1920, rate: 59_940)
        let modes = [mode(1600), normal, retina, mode(1920, rate: 120_000)]
        XCTAssertEqual(preview(.toggleHiDPI, current: normal, modes: modes), retina)
        XCTAssertEqual(preview(.toggleHiDPI, current: retina, modes: modes), normal)
        XCTAssertNil(preview(.toggleHiDPI, current: normal, modes: [normal, mode(1600)]))
    }

    func testRefreshStepsKeepRenderingSizeAndNeverTreatAutomaticAsZero() {
        let automatic = mode(1920, rate: 0), low = mode(1920, rate: 59_940)
        let current = mode(1920), high = mode(1920, rate: 120_000)
        let modes = [mode(1600, rate: 90_000), mode(1920, scale: 1, rate: 75_000),
                     automatic, low, current, high]
        XCTAssertEqual(preview(.refreshRateDown, current: current, modes: modes), low)
        XCTAssertEqual(preview(.refreshRateUp, current: low, modes: modes), current)
        XCTAssertEqual(preview(.refreshRateUp, current: current, modes: modes), high)
        XCTAssertNil(preview(.refreshRateUp, current: high, modes: modes))
        XCTAssertNil(preview(.refreshRateDown, current: low, modes: modes))
        XCTAssertNil(preview(.refreshRateUp, current: automatic, modes: modes))
    }

    func testScaleKeysKeepDensityAndAspectRatio() {
        let low = mode(1280), current = mode(1600), high = mode(1920)
        let modes = [low, screen(1, builtIn: true).current, current, mode(1760, scale: 1), high]
        XCTAssertEqual(preview(.largerText, current: current, modes: modes), low)
        XCTAssertEqual(preview(.moreSpace, current: current, modes: modes), high)
        XCTAssertNil(preview(.moreSpace, current: high, modes: modes))
    }

    func testOnlySleepIgnoresMissingPointerScreen() {
        let screens = [screen(3, builtIn: false)]
        let actions: [ShortcutAction] = [.nextFavorite, .previousFavorite, .toggleHiDPI, .refreshRateUp,
                                         .refreshRateDown, .largerText, .moreSpace]
        for action in actions {
            guard case .unavailable = ScreenShortcut.resolve(action, screens: screens, pointer: nil, favorites: [:])
            else { return XCTFail("指针屏缺失时不应改动主屏") }
        }
        guard case .sleep = ScreenShortcut.resolve(.sleepDisplays, screens: screens, pointer: nil, favorites: [:])
        else { return XCTFail("显示器睡眠不依赖指针位置") }
    }

    func testExistingShortcutArchiveDecodesWithoutEnablingNewActions() throws {
        let archive = Data(#"["moreSpace",{"code":0,"modifiers":256,"keyName":"A"}]"#.utf8)
        let bindings = try JSONDecoder().decode([ShortcutAction: ShortcutKey].self, from: archive)
        XCTAssertEqual(bindings[.moreSpace]?.label, "⌘A")
        XCTAssertEqual(bindings.count, 1)
        XCTAssertNil(bindings[.sleepDisplays])
    }

    private func screen(_ id: CGDirectDisplayID, builtIn: Bool) -> DisplayInfo {
        let mode = DisplayMode(width: 1440, height: 900, pixelWidth: 2880, pixelHeight: 1800, milliHz: 60_000)
        return DisplayInfo(id: id, uuid: "fixture-\(id)", name: "Test", builtIn: builtIn, primary: !builtIn,
                           current: mode, modes: [mode])
    }

    func testDedicatedPanelHotkeysNeverFallBackToExternalDisplays() {
        let other = screen(3, builtIn: false)
        let displays = [other, screen(1, builtIn: true)]
        func select(_ action: ShortcutAction, _ policy: BrightnessTarget,
                    _ screens: [DisplayInfo], pointer: CGDirectDisplayID? = 3) -> [CGDirectDisplayID] {
            policy.select(action, screens: screens, pointer: pointer, focus: {
                XCTFail("不应读取焦点"); return nil
            }, bounds: { _ in XCTFail("不应读取屏幕位置"); return .zero }).map(\.id)
        }
        for policy in BrightnessTarget.allCases {
            XCTAssertEqual(select(.panelDown, policy, displays), [1])
            XCTAssertEqual(select(.finePanelUp, policy, displays), [1])
            XCTAssertEqual(select(.panelUp, policy, [other]), [])
            XCTAssertEqual(select(.fineVolumeUp, policy, displays), [])
            XCTAssertEqual(select(.toggleHiDPI, policy, displays), [])
        }
        XCTAssertEqual(select(.backlightUp, .pointer, displays), [3])
        XCTAssertEqual(select(.backlightUp, .pointer, displays, pointer: nil), [])
        XCTAssertEqual(select(.dimmer, .main, displays, pointer: 1), [3])
        XCTAssertEqual(select(.brighter, .all, displays), [3, 1])
        XCTAssertEqual(select(.fineCombinedDown, .all, displays), [3, 1])
        XCTAssertEqual(select(.combinedUp, .main, displays), [3])
        XCTAssertEqual(select(.dimmer, .focus, [other]), [3])
    }

    func testBrightnessFollowsLargestFocusedOverlapWithoutGuessing() {
        let screens = [screen(1, builtIn: true), screen(3, builtIn: false)]
        func select(_ frame: CGRect?) -> [CGDirectDisplayID] {
            BrightnessTarget.focus.select(.backlightDown, screens: screens, pointer: 1,
                                          focus: { frame }, bounds: { id in
                CGRect(x: id == 1 ? 0 : -1600, y: 0, width: 1600, height: 900)
            }).map(\.id)
        }
        XCTAssertEqual(select(CGRect(x: -520, y: 10, width: 800, height: 600)), [3])
        XCTAssertEqual(select(CGRect(x: 7000, y: 0, width: 800, height: 600)), [])
        XCTAssertEqual(select(nil), [])
    }

    @MainActor
    func testBacklightBurstCoalescesAndPreservesDirectionAtMaximum() async throws {
        let keys = BacklightKeys()
        let panel = screen(1, builtIn: true)
        var writes = [Double]()
        func enqueue(_ up: Bool) async throws {
            let next = try await keys.adjust(panel, delta: up ? 0.0625 : -0.0625, read: {
                XCTFail("重复读取背光")
                return 0
            }, write: { _ in XCTFail("并发写入背光") })
            XCTAssertNil(next)
        }
        let result = try await keys.adjust(panel, delta: 0.0625) {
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

    func testFineKeysUseStandardTargetsWithIndependentDeltas() {
        let steps = AdjustmentSteps(total: 100, standard: 10, fine: 2)
        let up: [ShortcutAction] = [.fineBrighter, .finePanelUp, .fineBacklightUp, .fineCombinedUp, .fineVolumeUp]
        let down: [ShortcutAction] = [.fineDimmer, .finePanelDown, .fineBacklightDown, .fineCombinedDown, .fineVolumeDown]
        XCTAssertEqual(ShortcutAction.allCases.compactMap { $0.delta(using: steps) }.count, 20)
        for action in up + down {
            let direction = up.contains(action) ? 1.0 : -1.0
            XCTAssertEqual(action.delta(using: steps), direction * 0.02)
            XCTAssertEqual(action.standardAction.delta(using: steps), direction * 0.1)
            XCTAssertTrue(action.title.contains("微调"))
        }
        XCTAssertNil(ShortcutAction.mute.delta(using: steps))
    }

    @MainActor
    func testMixedStepsClampBeforeReversingAndIsolateCombinedScale() async throws {
        let keys = BacklightKeys()
        let panel = screen(1, builtIn: true)
        let options = BrightnessOptions(enabled: true, mapping: .init(switchover: 0.5))
        var writes = [Double]()
        let result = try await keys.adjust(panel, delta: 0.125) {
            let queued = try await keys.adjust(panel, delta: -0.015625, read: {
                XCTFail("连按不应重复读取"); return 0
            }, write: { _ in XCTFail("连按不应同时写入") })
            XCTAssertNil(queued)
            do {
                _ = try await keys.adjustCombined(panel, delta: 0.125, options: options,
                                                  read: { BacklightSample(level: 0.25) },
                                                  software: { 1 }, write: { _ in XCTFail("不能混用量程") })
                XCTFail("切换量程前必须结束上次调节")
            } catch is AdvancedDisplayError {}
            return 0.99
        } write: { writes.append($0) }
        XCTAssertEqual(writes, [0.984375])
        XCTAssertEqual(result, 0.984375)
    }

    @MainActor
    func testCombinedKeysRequireOptInAndKnownPosition() async throws {
        let keys = BacklightKeys()
        let panel = screen(1, builtIn: true)
        var reads = 0
        var writes = [Double]()
        func adjust(enabled: Bool, level: Double) async throws -> Double? {
            let options = BrightnessOptions(enabled: enabled, mapping: .init(switchover: 0.5, minimum: 0.1))
            return try await keys.adjustCombined(panel, delta: -0.0625, options: options) {
                reads += 1
                return BacklightSample(level: level)
            } software: { 0.5 } write: { writes.append($0) }
        }
        for enabled in [false, true] {
            do {
                _ = try await adjust(enabled: enabled, level: 0.06)
                XCTFail("禁止从未知位置调节")
            } catch is AdvancedDisplayError {}
        }
        XCTAssertEqual(reads, 1)
        XCTAssertTrue(writes.isEmpty)
        let position = try await adjust(enabled: true, level: 0.1)
        XCTAssertEqual(position, 0.1875)
        XCTAssertEqual(writes, [0.1875])
    }

    @MainActor
    func testReadFailureClearsQueuedChanges() async throws {
        let panel = screen(1, builtIn: true)
        let keys = BacklightKeys()
        do {
            _ = try await keys.adjust(panel, delta: 0.0625, read: { throw HardwareError.noDevice },
                                     write: { _ in XCTFail("读取失败后不应写入") })
            XCTFail("应报告设备离线")
        } catch let error as HardwareError {
            XCTAssertEqual(error, .noDevice)
        }
        let result = try await keys.adjust(panel, delta: -0.0625, read: { 0.02 }, write: { XCTAssertEqual($0, 0) })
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
