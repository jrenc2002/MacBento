/**
 * [INPUT]: 每项测试独立的偏好域、反向框选与合成的多屏桌面。
 * [OUTPUT]: 验证网格预设只保存相对行列、动态选屏、确认冲突和异常存档保护。
 * [POS]: Tiling 的离线预设测试。不打开面板、不读取真实窗口或应用偏好。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class WindowPresetTests: XCTestCase {
    private func isolatedDefaults() throws -> UserDefaults {
        let suite = "MacBentoTests.WindowPresets." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return defaults
    }

    private func region(columns: Int = 6, rows: Int = 4) throws -> WindowGrid {
        try XCTUnwrap(WindowGrid(columns: columns, rows: rows,
                                from: CGPoint(x: 599, y: 399), to: CGPoint(x: 345, y: 215),
                                in: CGSize(width: 600, height: 400)))
    }

    func testReadOnDemandAndStoreOnlyNameAndRelativeGrid() throws {
        let defaults = try isolatedDefaults()
        let reader = WindowPresetStore(defaults: defaults)
        XCTAssertEqual(try reader.read(), [])
        XCTAssertNil(defaults.object(forKey: WindowPresetStore.key))
        let saved = try WindowPreset(name: "  写作区  ", grid: region())
        XCTAssertEqual(saved.name, "写作区")
        _ = try WindowPresetStore(defaults: defaults).save(saved)
        XCTAssertEqual(try reader.read(), [saved])

        let bytes = try XCTUnwrap(defaults.data(forKey: WindowPresetStore.key))
        let archive = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        XCTAssertEqual(Set(archive.keys), ["version", "presets"])
        let presets = try XCTUnwrap(archive["presets"] as? [[String: Any]])
        let record = try XCTUnwrap(presets.first)
        XCTAssertEqual(Set(record.keys), ["name", "grid"])
        let grid = try XCTUnwrap(record["grid"] as? [String: Int])
        XCTAssertEqual(grid, ["columns": 6, "rows": 4, "left": 3, "top": 2, "right": 6, "bottom": 4])
    }

    func testReloadUsesCurrentScreenAndCurrentGap() throws {
        let store = WindowPresetStore(defaults: try isolatedDefaults())
        _ = try store.save(WindowPreset(name: "右下", grid: region()))
        let preset = try XCTUnwrap(try store.read().first)
        let screens = [CGRect(x: -1581, y: -490, width: 1581, height: 877),
                       CGRect(x: 0, y: 25, width: 1301, height: 1100)]
        for screen in screens {
            for gap in [CGFloat(0), 11, 32] {
                let expected = try XCTUnwrap(WindowTile.tileBottomRight.target(for: screen, screens: screens, gap: gap))
                XCTAssertEqual(preset.grid.target(for: screen, screens: screens, gap: gap), expected)
            }
        }
    }

    func testReplaceAndRemoveRequireSameSavedRecord() throws {
        let store = WindowPresetStore(defaults: try isolatedDefaults())
        let first = try WindowPreset(name: "Writer", grid: region())
        let other = try WindowPreset(name: "浏览器", grid: region(columns: 3))
        let replacement = try WindowPreset(name: " writer ", grid: region(rows: 12))
        _ = try store.save(first)
        _ = try store.save(other)
        XCTAssertThrowsError(try store.save(replacement))
        XCTAssertThrowsError(try store.save(replacement, replacing: other))
        XCTAssertEqual(try store.read(), [first, other])
        XCTAssertEqual(try store.save(replacement, replacing: first), [replacement, other])
        XCTAssertThrowsError(try store.remove(first))
        XCTAssertThrowsError(try store.save(first, replacing: first))
        XCTAssertEqual(try store.remove(replacement), [other])
        XCTAssertTrue(try store.remove(other).isEmpty)
    }

    func testNameAndCountLimitsPermitReplacementWhenFull() throws {
        let grid = try region()
        let limit = String(repeating: "窗", count: WindowPreset.maxNameLength)
        for name in ["", "  \t", "两\n行", "中\u{0}断", limit + "窗"] {
            XCTAssertThrowsError(try WindowPreset(name: name, grid: grid))
        }
        XCTAssertNoThrow(try WindowPreset(name: limit, grid: grid))
        let store = WindowPresetStore(defaults: try isolatedDefaults())
        for index in 0..<WindowPresetStore.capacity {
            _ = try store.save(WindowPreset(name: "分屏 \(index)", grid: grid))
        }
        XCTAssertThrowsError(try store.save(WindowPreset(name: "多余", grid: grid)))
        let saved = try XCTUnwrap(try store.read().first)
        let replacement = try WindowPreset(name: saved.name, grid: region(columns: 12, rows: 2))
        XCTAssertEqual(try store.save(replacement, replacing: saved).first, replacement)
    }

    func testMalformedRangesAndUnknownArchivesCannotBeOverwritten() throws {
        let defaults = try isolatedDefaults()
        let store = WindowPresetStore(defaults: defaults)
        let preset = try WindowPreset(name: "已存", grid: region())
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(preset))
        let record = try XCTUnwrap(object as? [String: Any])
        var damaged = [Data("broken".utf8), Data(#"{"version":2,"presets":[]}"#.utf8)]
        for (field, value) in [("columns", 13), ("rows", 1), ("left", -1), ("right", 3),
                               ("top", Int.max), ("bottom", 1), ("bottom", 5)] {
            var bad = record
            var fields = try XCTUnwrap(record["grid"] as? [String: Int])
            fields[field] = value
            bad["grid"] = fields
            damaged.append(try JSONSerialization.data(withJSONObject: ["version": 1, "presets": [bad]]))
        }
        damaged.append(try JSONSerialization.data(withJSONObject: ["version": 1, "presets": [record, record]]))
        for bytes in damaged {
            defaults.set(bytes, forKey: WindowPresetStore.key)
            XCTAssertThrowsError(try store.read())
            XCTAssertThrowsError(try store.save(preset))
            XCTAssertThrowsError(try store.remove(preset))
            XCTAssertEqual(defaults.data(forKey: WindowPresetStore.key), bytes)
        }
    }
}
