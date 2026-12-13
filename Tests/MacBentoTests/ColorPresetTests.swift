/**
 * [INPUT]: 独立偏好域、合成的显示器 UUID、整体与通道曲线、模拟的校色写入回调。
 * [OUTPUT]: 验证按屏隔离、命名冲突、坏档保护、撤销、暂停调色与曲线失败时保留亮度。
 * [POS]: Color 的离线预设测试。不查询实体屏或应用的真实偏好。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class ColorPresetTests: XCTestCase {
    private func isolatedDefaults() throws -> UserDefaults {
        let suite = "MacBentoTests.ColorPresets." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return defaults
    }

    private let reading = ColorPresetValues(brightness: 0.62, tone: ToneSettings(
        temperature: 0.37, contrast: 0.82, gamma: 1.15, red: 1.05, green: 0.95, blue: 0.68,
        highlights: -0.1, shadows: 0.2,
        redCurve: .init(gamma: 1.1, highlights: -0.5, shadows: 0.7),
        greenCurve: .init(gamma: 0.6, highlights: 1, shadows: 0),
        blueCurve: .init(gamma: 2, highlights: 0.5, shadows: -1)
    ))

    func testEveryToneChannelAndBrightnessRoundTripByDisplay() throws {
        let defaults = try isolatedDefaults()
        let uuid = UUID().uuidString
        let first = ColorPresetStore(displayUUID: uuid.lowercased(), defaults: defaults)
        let second = ColorPresetStore(displayUUID: UUID().uuidString, defaults: defaults)
        let record = try ColorPreset(name: "  夜间阅读  ", values: reading)
        XCTAssertEqual(record.name, "夜间阅读")
        XCTAssertEqual(try first.save(record), [record])
        XCTAssertEqual(try ColorPresetStore(displayUUID: uuid, defaults: defaults).read(), [record])
        XCTAssertTrue(try second.read().isEmpty)
        let neutral = try ColorPreset(name: record.name, values: .init())
        XCTAssertEqual(try second.save(neutral), [neutral])
        XCTAssertTrue(try first.remove(record).isEmpty)
        XCTAssertNil(defaults.object(forKey: first.key))
        XCTAssertEqual(try second.read(), [neutral])
        XCTAssertThrowsError(try ColorPresetStore(displayUUID: "", defaults: defaults).save(record))
    }

    func testRenamingReplacingAndRemovingRequireTheConfirmedRecord() throws {
        let store = ColorPresetStore(displayUUID: UUID().uuidString, defaults: try isolatedDefaults())
        let old = try ColorPreset(name: "Read", values: reading)
        let new = try ColorPreset(name: "READ", values: .init())
        let other = try ColorPreset(name: "Other", values: reading)
        _ = try store.save(old)
        _ = try store.save(other)
        XCTAssertThrowsError(try store.save(new))
        XCTAssertThrowsError(try store.save(other, replacing: old))
        XCTAssertEqual(try store.save(new, replacing: old), [new, other])
        XCTAssertThrowsError(try store.remove(old))
        let renamed = try ColorPreset(name: "原始画面", values: new.values)
        XCTAssertThrowsError(try store.save(renamed, replacing: old))
        XCTAssertEqual(try store.save(renamed, replacing: new), [renamed, other])
        XCTAssertEqual(try store.read(), [renamed, other])
    }

    func testCapacityAllowsReplacementButRejectsAdditionalNames() throws {
        let store = ColorPresetStore(displayUUID: UUID().uuidString, defaults: try isolatedDefaults())
        for index in 0..<ColorPresetStore.capacity {
            _ = try store.save(ColorPreset(name: String(index), values: reading))
        }
        let first = try XCTUnwrap(store.read().first)
        let renamed = try ColorPreset(name: "阅读", values: reading)
        XCTAssertThrowsError(try store.save(renamed))
        XCTAssertEqual(try store.save(renamed, replacing: first).first, renamed)
        XCTAssertEqual(try store.read().count, ColorPresetStore.capacity)
    }

    func testAllRangesAndNamesAreCheckedBeforeSaving() throws {
        for name in [" ", "夜\n间", "不\t行", String(repeating: "色", count: 41)] {
            XCTAssertThrowsError(try ColorPreset(name: name, values: reading))
        }
        let paths: [WritableKeyPath<ColorPresetValues, Double>] = [
            \.brightness, \.tone.temperature, \.tone.contrast, \.tone.gamma,
            \.tone.red, \.tone.green, \.tone.blue, \.tone.highlights, \.tone.shadows,
            \.tone.redCurve.gamma, \.tone.greenCurve.highlights, \.tone.blueCurve.shadows
        ]
        for path in paths {
            for number in [Double.nan, .infinity, -2, 2.01] {
                var invalid = reading
                invalid[keyPath: path] = number
                XCTAssertThrowsError(try ColorPreset(name: "无效", values: invalid))
                XCTAssertThrowsError(try ColorPresetChange(.apply(invalid), current: .init(), previous: nil))
            }
        }
        let boundaries = ColorPresetValues(brightness: 0, tone: ToneSettings(
            temperature: -1, contrast: 1.6, gamma: 0.5, red: 0.5, green: 1.5, highlights: 1, shadows: -1
        ))
        XCTAssertNoThrow(try ColorPreset(name: "边界", values: boundaries))
    }

    func testUnknownVersionInvalidParameterAndUnreadableDataStayUntouched() throws {
        let defaults = try isolatedDefaults()
        let store = ColorPresetStore(displayUUID: UUID().uuidString, defaults: defaults)
        let record = try ColorPreset(name: "阅读", values: reading)
        _ = try store.save(record)
        let original = try XCTUnwrap(defaults.data(forKey: store.key))
        let source = try XCTUnwrap(String(data: original, encoding: .utf8))
        for bad in [
            Data("!".utf8),
            Data(source.replacingOccurrences(of: "\"version\":1", with: "\"version\":2").utf8),
            Data(source.replacingOccurrences(of: "\"brightness\":0.62", with: "\"brightness\":-1").utf8)
        ] {
            XCTAssertNotEqual(bad, original)
            defaults.set(bad, forKey: store.key)
            XCTAssertThrowsError(try store.read())
            XCTAssertThrowsError(try store.save(record))
            XCTAssertThrowsError(try store.remove(record))
            XCTAssertEqual(defaults.data(forKey: store.key), bad)
        }
    }

    func testUndoRestoresPreviousParametersOnlyOnceAndKeepsPause() throws {
        let before = ColorPresetValues(brightness: 0.75)
        let apply = try ColorPresetChange(.apply(reading), current: before, previous: nil)
        var tone = ToneAdjustment()
        var shade = 1.0
        try apply.commit(suspended: true, writeTone: { tone = $0; return true }, setShade: { shade = $0 })
        XCTAssertEqual(tone.settings, reading.tone)
        XCTAssertEqual(tone.effective, ToneSettings())
        XCTAssertEqual(shade, reading.brightness)
        let repeated = try ColorPresetChange(.apply(reading), current: apply.next, previous: apply.undo)
        XCTAssertEqual(repeated.undo, before)
        let undo = try ColorPresetChange(.undo, current: reading, previous: repeated.undo)
        XCTAssertEqual(undo.next, before)
        XCTAssertNil(undo.undo)
        XCTAssertThrowsError(try ColorPresetChange(.undo, current: before, previous: undo.undo))
    }

    func testCurveFailureNeverChangesBrightness() throws {
        let change = try ColorPresetChange(.apply(reading), current: .init(), previous: nil)
        var requested: ToneSettings?
        XCTAssertThrowsError(try change.commit(suspended: false, writeTone: {
            requested = $0.effective
            return false
        }, setShade: { _ in XCTFail("写入曲线失败时不应改动软件亮度") }))
        XCTAssertEqual(requested, reading.tone)
    }
}
