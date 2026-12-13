/**
 * [INPUT]: 合成桌面模式和同名设备。按需启用实机只读测试。
 * [OUTPUT]: 验证快捷指令选择器按身份恢复、过滤重复项、搜索模式并区分刷新率和渲染像素。
 * [POS]: 默认不访问设备。实机用例只读取当前模式、旋转、HDR 和铰链，不创建系统快捷指令或写入设置。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppIntents
import XCTest
import CoreGraphics
@testable import MacBento

final class ShortcutIntentTests: XCTestCase {
    private let current = DisplayMode(width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, milliHz: 60000)

    private func screen(_ id: UInt32, _ uuid: String, modes: [DisplayMode] = []) -> DisplayInfo {
        DisplayInfo(id: id, uuid: uuid, name: "Desk", builtIn: false, primary: id == 1,
                    current: current, modes: modes + [current])
    }

    @MainActor func testResolveAfterReconnectRequiresUniqueIdentity() throws {
        let saved = ShortcutDisplay(screen(1, "Original"))
        let reconnected = screen(7, "Original")
        let replacement = screen(1, "Other")
        let duplicate = screen(9, "original")
        XCTAssertEqual(try saved.resolve(in: [replacement, reconnected]).id, 7)
        XCTAssertThrowsError(try saved.resolve(in: [replacement]))
        XCTAssertThrowsError(try saved.resolve(in: [duplicate, reconnected]))
        let list = [screen(2, ""), replacement, duplicate, reconnected]
        XCTAssertEqual(ShortcutDisplay.distinct(list).map(\.id), [1])
        XCTAssertEqual(ShortcutMode.choices(list).map(\.display.id), ["Other"])
    }

    func testModeSearchMatchesOnlyTheRequestedDeviceAndRate() throws {
        let fast = DisplayMode(width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, milliHz: 120000)
        let native = DisplayMode(width: 1280, height: 720, pixelWidth: 1280, pixelHeight: 720, milliHz: 60000)
        let options = ShortcutMode.choices([screen(1, "Desk-A", modes: [native, fast]), screen(4, "Desk-B")])
        XCTAssertEqual(options.count, 4)
        XCTAssertEqual(Set(options.map(\.id)).count, 4)
        XCTAssertEqual(options.first?.mode, current)
        XCTAssertEqual(options.filter { $0.matches("HiDPI 1280x720 120") }.map(\.mode), [fast])
        XCTAssertEqual(options.filter { $0.matches("desk-b") }.map(\.mode), [current])
        XCTAssertEqual(options.filter { $0.matches("1920x1080") }.count, 0)
    }

    func testWritingRequiresAuthentication() {
        XCTAssertEqual(SetDisplayModeIntent.authenticationPolicy, .requiresAuthentication)
        XCTAssertEqual(SetBrightnessIntent.authenticationPolicy, .requiresAuthentication)
        XCTAssertEqual(SetNightShiftIntent.authenticationPolicy, .requiresAuthentication)
        XCTAssertEqual(SetTrueToneIntent.authenticationPolicy, .requiresAuthentication)
        XCTAssertEqual(SetHDRIntent.authenticationPolicy, .requiresAuthentication)
        XCTAssertEqual(SetRotationIntent.authenticationPolicy, .requiresAuthentication)
    }

    func testRotationRoundTripPreservesAllAndOnlyQuarterTurns() throws {
        XCTAssertEqual(ShortcutRotation.allCases.map(\.degrees), DisplayAdjustment.angles)
        for option in ShortcutRotation.allCases {
            XCTAssertEqual(try ShortcutRotation.decode(.rotation(option.degrees)), option)
        }
        XCTAssertThrowsError(try ShortcutRotation.decode(.rotation(45)))
        XCTAssertThrowsError(try ShortcutRotation.decode(.hdr(true)))
    }

    @MainActor func testReadOnlyActionsOnClosedAwakeLaptop() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["MACBENTO_TEST_AWAKE_LID"] == "1",
                          "仅在合盖且内屏保持唤醒时读取实际动作。")
        let angle = try await ReadHingeAngleIntent().perform()
        let closed = try await ReadLidClosedIntent().perform()
        XCTAssertEqual(angle.value, 0)
        XCTAssertEqual(closed.value, true)
        let screens = try await DisplayEntityQuery().suggestedEntities()
        let screen = try XCTUnwrap(screens.first)
        let read = ReadDisplayModeIntent()
        read.display = screen
        let result = try await read.perform()
        let mode = try XCTUnwrap(result.value)
        let resolved = try await ModeEntityQuery().entities(for: [mode.id])
        XCTAssertEqual(resolved.map(\.id), [mode.id])
        XCTAssertEqual(mode.display.id, screen.id)
        let desktop = try screen.resolve()
        let rotation = ReadRotationIntent()
        rotation.display = screen
        let actual = try await rotation.perform()
        XCTAssertEqual(actual.value?.degrees, Int32(CGDisplayRotation(desktop.id).rounded()))
        let hdr = ReadHDRIntent()
        hdr.display = screen
        let state = AdvancedDisplayAPI.snapshot(desktop.id).hdr
        do {
            let enabled = try await hdr.perform()
            XCTAssertNotNil(state)
            XCTAssertEqual(enabled.value, state)
        } catch DisplayAdjustment.Issue.unavailable {
            XCTAssertNil(state)
        }
    }
}
