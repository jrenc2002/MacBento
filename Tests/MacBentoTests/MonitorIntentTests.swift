/**
 * [INPUT]: 同名桌面、量程变化、身份变化和内存中的显示通道。
 * [OUTPUT]: 验证外屏快捷指令的选择、实际档位、静音、拒绝越界、设备换接与写入授权。
 * [POS]: 默认仅使用内存数据。实机开关只核对外屏列表，并确认读取动作拒绝内屏。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppIntents
import XCTest
@testable import MacBento

final class MonitorIntentTests: XCTestCase {
    private func screen(_ id: UInt32, _ uuid: String, builtIn: Bool = false) -> DisplayInfo {
        DisplayInfo(id: id, uuid: uuid, name: "工作", builtIn: builtIn, primary: false,
                    current: .init(width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, milliHz: 60000),
                    modes: [])
    }

    @MainActor func testOnlyUniqueExternalMonitorsAndSameUUIDAfterReconnection() throws {
        let saved = ShortcutMonitor(screen(12, "one"))
        let panel = screen(1, "other", builtIn: true)
        let replacement = screen(12, "two")
        let same = screen(22, "one")
        let screens = [panel, replacement, same, screen(33, "virtual"), screen(34, "unknown")]
        let candidates = ShortcutMonitor.choices(screens, eligible: { $0 == 12 || $0 == 22 || $0 == 1 })
        XCTAssertEqual(candidates.map(\.id), ["two", "one"])
        XCTAssertEqual(try saved.resolve(in: screens, eligible: { _ in true }).id, 22)
        XCTAssertThrowsError(try saved.resolve(in: [replacement], eligible: { _ in true }))
        XCTAssertThrowsError(try saved.resolve(in: [same], eligible: { _ in false }))
        XCTAssertThrowsError(try saved.resolve(in: [same, screen(2, "one")], eligible: { _ in true }))
        XCTAssertThrowsError(try saved.resolve(in: [screen(1, "one", builtIn: true)], eligible: { _ in true }))
    }

    func testReadOneControlAndSkipWritesOnSameStep() throws {
        let input = DDCReading(current: 8, maximum: 24)
        for command in [MonitorCommand.volume(nil), .contrast(nil), .volume(33), .contrast(33.33)] {
            var reads = 0
            let result = try command.apply(current: { true }, read: {
                reads += 1
                return input
            }, write: { _ in XCTFail() })
            XCTAssertEqual(result, input)
            XCTAssertEqual(reads, 1)
        }
    }

    func testScaleToActualHardwareRangeAndReadBack() throws {
        for command in [MonitorCommand.volume(25.5), .contrast(25.5)] {
            var raw: UInt16 = 15
            var writes = [UInt16]()
            let result = try command.apply(current: { true }, read: {
                .init(current: raw, maximum: 40)
            }, write: {
                raw = $0
                writes.append($0)
            })
            XCTAssertEqual(writes, [10])
            XCTAssertEqual(result.fraction, 0.25)
        }
        XCTAssertEqual(MonitorCommand.contrast(nil).feature, .contrast)
        XCTAssertEqual(MonitorCommand.volume(nil).feature, .volume)
    }

    func testMuteIsAbsoluteAndValidatesBothReads() throws {
        var raw: UInt16 = 1
        var writes = [UInt16]()
        for request: Bool? in [nil, true, false, false, true] {
            let action = MonitorCommand.mute(request)
            XCTAssertEqual(action.feature, .mute)
            let result = try action.apply(current: { true }, read: { .init(current: raw, maximum: 0) },
                                          write: { raw = $0; writes.append(raw) })
            XCTAssertEqual(result.current, request == false ? 2 : 1)
        }
        XCTAssertEqual(writes, [2, 1])
        for command in [MonitorCommand.mute(nil), .mute(true), .mute(false)] {
            XCTAssertThrowsError(try command.apply(current: { true }, read: { .init(current: 3, maximum: 3) },
                                                   write: { _ in XCTFail() }))
        }
    }

    func testInvalidRangesAndIdentityChangesStopBeforeWrite() {
        for command in [MonitorCommand.volume(100.01), .contrast(-1), .volume(.nan), .contrast(.infinity)] {
            XCTAssertThrowsError(try command.apply(current: { true }, read: { .init(current: 12, maximum: 100) },
                                                   write: { _ in XCTFail() }))
        }
        for input in [DDCReading(current: 0, maximum: 0), .init(current: 11, maximum: 10)] {
            for command in [MonitorCommand.volume(nil), .contrast(100)] {
                XCTAssertThrowsError(try command.apply(current: { true }, read: { input }, write: { _ in XCTFail() }))
            }
        }
        var online = true
        XCTAssertThrowsError(try MonitorCommand.volume(20).apply(current: { online }, read: {
            online = false
            return .init(current: 2, maximum: 30)
        }, write: { _ in XCTFail() }))
    }

    func testStaleReadbackAndRangeChangesFail() {
        for stale in [DDCReading(current: 7, maximum: 10), .init(current: 8, maximum: 11)] {
            var reading = DDCReading(current: 7, maximum: 10)
            XCTAssertThrowsError(try MonitorCommand.contrast(80).apply(current: { true }, read: { reading },
                                                                       write: { _ in reading = stale })) {
                XCTAssertEqual($0 as? HardwareError, .writeFailed)
            }
        }
    }

    @MainActor func testBuiltInPanelIsExcludedFromMonitorActions() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["MACBENTO_TEST_AWAKE_LID"] == "1",
                          "只在内屏在线并保持唤醒时验证。")
        let screens = DisplayCatalog.screens(includeModes: false)
        let panel = try XCTUnwrap(screens.first(where: \.builtIn))
        let choices = try await MonitorEntityQuery().suggestedEntities()
        XCTAssertFalse(choices.contains { $0.id == panel.uuid })
        let action = ReadMonitorVolumeIntent()
        action.monitor = ShortcutMonitor(panel)
        do {
            _ = try await action.perform()
            XCTFail("内屏不能作为外屏音量目标")
        } catch {
            XCTAssertEqual(error as? HardwareError, .unavailable)
        }
    }

    func testAllMonitorWritesRequireAuthentication() {
        XCTAssertEqual(SetMonitorMuteIntent.authenticationPolicy, .requiresAuthentication)
        XCTAssertEqual(SetMonitorVolumeIntent.authenticationPolicy, .requiresAuthentication)
        XCTAssertEqual(SetMonitorContrastIntent.authenticationPolicy, .requiresAuthentication)
    }
}
