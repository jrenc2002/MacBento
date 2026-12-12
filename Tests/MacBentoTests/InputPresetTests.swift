/**
 * [INPUT]: 合成接口声明、用户草稿和临时偏好域。
 * [OUTPUT]: 验证编号解析、声明与手动入口、分组顺序、按屏保存、开关、冲突和过期确认。
 * [POS]: Hardware 的离线回归。只校验设置与选择，不枚举或控制实际设备。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class InputPresetTests: XCTestCase {
    private let hdmi = InputPreset(code: 17, name: "工作台", icon: .desktopcomputer, group: 2)
    private let console = InputPreset(code: 18, name: "游戏机", icon: .gamecontroller, group: 1)

    func testInputCodesAreDecimalUnlessPrefixed() {
        XCTAssertEqual(InputPreset.parse(" 17 "), 17)
        XCTAssertEqual(InputPreset.parse("11"), 11)
        XCTAssertEqual(InputPreset.parse("0x11"), 17)
        XCTAssertEqual(InputPreset.parse("0Xff"), 255)
        XCTAssertEqual(InputPreset.parse("1"), 1)
        for value in ["", "0", "0x0", "-1", "+1", "3.0", "0x", "FF", "0x100", "256", "0x+1", "3\n4"] {
            XCTAssertNil(InputPreset.parse(value), value)
        }
    }

    func testReportedAndManualListsNeverClaimTheSameSource() throws {
        var settings = InputPresets(uuid: "outer")
        let report = try DDCCapabilities(raw: "(vcp(60(11 12 C1)))")
        XCTAssertEqual(settings.choices(reported: nil).map(\.code), DDCInput.standard)
        XCTAssertEqual(settings.choices(reported: []).map(\.code), DDCInput.standard)
        XCTAssertEqual(settings.choices(reported: report.inputs).map(\.code), [17, 18, 193])
        XCTAssertTrue(settings.visible.isEmpty)
        settings.setEnabled(true, reported: report.inputs)
        XCTAssertEqual(settings.entries.map(\.code), [17, 18, 193])
        XCTAssertEqual(settings.choices(reported: [11, 12]), settings.entries)
        XCTAssertEqual(settings.label(for: 193), "接口 0xC1")
        XCTAssertEqual(settings.label(for: 17), "HDMI 1 · 0x11")
        XCTAssertEqual(report.inputs, [17, 18, 193])
    }

    func testOrderingHiddenCurrentAndDisabledEntries() {
        let hidden = InputPreset(code: 15, name: "备用", group: 0)
        let last = InputPreset(code: 16, name: "投影", group: 4)
        let extra = InputPreset(code: 79, name: "扩展坞", group: 2)
        var settings = InputPresets(uuid: "outer", enabled: true, entries: [last, hdmi, console, hidden, extra])
        XCTAssertEqual(settings.visible, [console, hdmi, extra, last])
        XCTAssertEqual(settings.label(for: 15), "备用 · 0x0F")
        settings.entries.swapAt(1, 4)
        XCTAssertEqual(settings.visible, [console, extra, hdmi, last])
        settings.setEnabled(false, reported: nil)
        XCTAssertTrue(settings.visible.isEmpty)
        XCTAssertEqual(settings.choices(reported: [15]).map(\.code), [15])
        XCTAssertEqual(settings.label(for: 15), "DisplayPort 1 · 0x0F")
        settings.setEnabled(true, reported: [18])
        XCTAssertEqual(settings.visible, [console, extra, hdmi, last])
        settings.entries = [hidden]
        XCTAssertTrue(settings.choices(reported: [17]).isEmpty)
    }

    func testRejectsDuplicateInvalidValuesAndControlCharacters() throws {
        for rows in [
            [hdmi, InputPreset(code: 17)], [InputPreset(code: 0)], [InputPreset(code: 256)],
            [InputPreset(code: 15, name: String(repeating: "名", count: 41))],
            [InputPreset(code: 15, name: "第一行\n第二行")], [InputPreset(code: 15, name: "A\u{1}B")],
            [InputPreset(code: 15, group: -1)], [InputPreset(code: 15, group: 5)]
        ] {
            XCTAssertThrowsError(try InputPresets(uuid: "outer", enabled: true, entries: rows).validate())
        }
        try InputPresets(uuid: "outer", enabled: true, entries: [InputPreset(code: 255, group: 0)]).validate()
    }

    func testStorageIsPerScreenAndResetRejectsConcurrentEdits() throws {
        let suite = "InputPresets." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = InputPresetStore(uuid: "first", defaults: defaults)
        let second = InputPresetStore(uuid: "second", defaults: defaults)
        let initial = try first.read()
        var saved = InputPresets(uuid: "first", enabled: true, entries: [hdmi, console])
        try first.save(saved, replacing: initial)
        XCTAssertEqual(try first.read(), saved)
        XCTAssertEqual(try second.read(), InputPresets(uuid: "second"))
        XCTAssertThrowsError(try second.save(saved, replacing: second.read()))
        XCTAssertThrowsError(try first.save(initial, replacing: initial))
        saved.enabled = false
        try first.save(saved, replacing: first.read())
        XCTAssertEqual(try first.read().entries, [hdmi, console])
        XCTAssertTrue(try first.read().visible.isEmpty)
        try first.save(initial, replacing: saved)
        XCTAssertNil(defaults.object(forKey: first.key))
    }

    func testUnknownOrMismatchedDataIsPreserved() throws {
        let suite = "InputPresets." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = InputPresetStore(uuid: "left", defaults: defaults)
        let empty = try store.read()
        let archive = try JSONEncoder().encode(InputPresets(uuid: "right", enabled: true, entries: [console]))
        for data in [Data(), archive, Data(repeating: 0, count: 256 * 1024 + 1)] {
            defaults.set(data, forKey: store.key)
            XCTAssertThrowsError(try store.read())
            XCTAssertThrowsError(try store.save(empty, replacing: empty))
            XCTAssertEqual(defaults.data(forKey: store.key), data)
        }
    }

    func testSelectionRevalidatesConfirmationAndCurrentList() throws {
        let settings = InputPresets(uuid: "outer", enabled: true, entries: [hdmi, console])
        try settings.validateSelection(hdmi, reported: nil, current: settings)
        var edited = settings
        edited.entries[0].name = "扩展坞"
        XCTAssertThrowsError(try settings.validateSelection(hdmi, reported: nil, current: edited))
        XCTAssertThrowsError(try settings.validateSelection(edited.entries[0], reported: nil, current: settings))
        edited.entries[0].group = 0
        XCTAssertThrowsError(try edited.validateSelection(edited.entries[0], reported: [17], current: edited))
        let manual = InputPresets(uuid: "outer")
        try manual.validateSelection(InputPreset(code: 17), reported: nil, current: manual)
        XCTAssertThrowsError(try manual.validateSelection(InputPreset(code: 17), reported: [18], current: manual))
        XCTAssertThrowsError(try manual.validateSelection(hdmi, reported: nil, current: manual))
    }
}
