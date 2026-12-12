/**
 * [INPUT]: 每个用例独立的 UserDefaults 偏好域、合成路由与内存色表
 * [OUTPUT]: 验证画面预设往返、私密信息排除、选择隔离、覆盖确认与损坏数据保护
 * [POS]: 不生成窗口、不枚举设备、不申请屏幕录制权限，不修改应用偏好
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class StreamPresetTests: XCTestCase {
    private func isolatedDefaults() throws -> UserDefaults {
        let suite = "MacBentoTests.StreamPresets." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return defaults
    }

    private func style() -> StreamImage {
        var image = StreamImage(scale: .fill, zoom: 1.75, anchor: .bottomRight,
                                crop: StreamCrop(x: 0.1, y: 0.2, width: 0.8, height: 0.5),
                                flipX: true, flipY: true, rotation: 270)
        image.filters.enabled = true
        image.filters.photoEffectEnabled = true
        image.filters.photoEffect = .instant
        image.filters.blendModeEnabled = true
        image.filters.blendMode = .softLight
        image.filters.median = true
        image.filters[.brightness] = -0.5
        image.filters[.pixellateScale] = 4
        image.filters[.blendStrength] = 0.25
        return image
    }

    private func cube(_ name: String) throws -> StreamCube {
        try StreamCube(name: name, text: """
        LUT_3D_SIZE 2
        0 0 0
        1 0 0
        0 1 0
        1 1 0
        0 0 1
        1 0 1
        0 1 1
        1 1 1
        """)
    }

    func testStoreAndReloadOnlyPictureParameters() throws {
        let defaults = try isolatedDefaults()
        let store = StreamPresetStore(defaults: defaults)
        XCTAssertTrue(try store.read().isEmpty)
        let image = style()
        let preset = try StreamPreset(name: "  海报预览  ", style: image)
        XCTAssertEqual(preset.name, "海报预览")
        _ = try store.save(preset)
        let fresh = StreamPresetStore(defaults: defaults)
        let saved = try XCTUnwrap(try fresh.read().first)
        XCTAssertEqual(preset, saved)
        let applied = try saved.applying(to: StreamImage())
        XCTAssertEqual(applied.crop, image.crop)
        XCTAssertEqual(applied.scale, image.scale)
        XCTAssertEqual(applied.zoom, image.zoom)
        XCTAssertEqual(applied.anchor, image.anchor)
        XCTAssertEqual(applied.flipX, image.flipX)
        XCTAssertEqual(applied.flipY, image.flipY)
        XCTAssertEqual(applied.rotation, image.rotation)
        XCTAssertEqual(applied.filters, image.filters)
        let restored = try StreamPreset(name: "原图", style: StreamImage()).applying(to: applied)
        XCTAssertNil(restored.crop)
        XCTAssertEqual(restored.filters, StreamVideoFilters())
    }

    @MainActor
    func testOnlySelectedOutputChangesWithNoSourceOrLUTInStorage() throws {
        let defaults = try isolatedDefaults()
        let store = StreamPresetStore(defaults: defaults)
        let request = try XCTUnwrap(StreamRequest(source: .window(812341), selection: [],
                                                 available: [], fps: 30, maxSide: 1920, cursor: true))
        let first = StreamRoute(request: request, target: 974012, title: "私密源窗口")
        let second = StreamRoute(request: request, target: nil, title: "其他窗口")
        var routes = StreamRoutes()
        routes.add(first)
        routes.add(second)
        let session = StreamSession(routes: routes)
        XCTAssertThrowsError(try session.preset(named: "输出", for: first.id))
        session.editing = first.id
        var image = style()
        image.color = .custom
        image.cube = try cube("/private/源色表.cube")
        session.style = image
        let preset = try session.preset(named: "网纹", for: first.id)
        _ = try store.save(preset)
        let data = try XCTUnwrap(defaults.data(forKey: StreamPresetStore.key))
        let archive = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let list = try XCTUnwrap(archive["presets"] as? [[String: Any]])
        let entry = try XCTUnwrap(list.first)
        XCTAssertEqual(Set(entry.keys), Set(["name", "crop", "scale", "zoom", "anchor",
                                             "rotation", "flipX", "flipY", "filters"]))
        let json = String(decoding: data, as: UTF8.self)
        let cubeData = try XCTUnwrap(image.cube?.data)
        for forbidden in [first.title, first.id.uuidString, "812341", "974012", "源色表", ".cube",
                          cubeData.base64EncodedString(), "/private/", "window", "device"] {
            XCTAssertFalse(json.contains(forbidden))
        }

        session.editing = second.id
        let destination = try cube("目标.cube")
        session.style = StreamImage(color: .custom, cube: destination)
        session.options = StreamWindowOptions(opacity: 0.3, clickThrough: true, locked: true,
                                              titleBar: false, shadow: false, floating: false)
        let options = session.options
        XCTAssertThrowsError(try session.apply(preset, to: first.id))
        XCTAssertEqual(session.style.rotation, 0)
        try session.apply(preset, to: second.id)
        XCTAssertEqual(session.options, options)
        XCTAssertEqual(session.style.cube?.name, destination.name)
        XCTAssertEqual(session.style.cube?.data, destination.data)
        XCTAssertEqual(session.style.color, .custom)
        XCTAssertEqual(session.style.filters, image.filters)
        XCTAssertEqual(session.routes.outputs(for: request).map(\.id), [first.id, second.id])
        XCTAssertNil(session.source)
        XCTAssertTrue(session.items.isEmpty)
        XCTAssertFalse(session.busy)
    }

    func testDuplicateRequiresExactPreviousRecordAndRemovalRejectsStaleConfirmation() throws {
        let defaults = try isolatedDefaults()
        let store = StreamPresetStore(defaults: defaults)
        let original = try StreamPreset(name: "Studio", style: style())
        let revised = try StreamPreset(name: " studio ", style: StreamImage())
        _ = try store.save(original)
        XCTAssertThrowsError(try store.save(revised)) { XCTAssertEqual($0 as? StreamPresetError, .duplicate) }
        XCTAssertEqual(try store.read(), [original])
        XCTAssertEqual(try store.save(revised, replacing: original), [revised])
        XCTAssertThrowsError(try store.remove(original)) { XCTAssertEqual($0 as? StreamPresetError, .changed) }
        XCTAssertThrowsError(try store.save(original, replacing: original))
        XCTAssertEqual(try store.read(), [revised])
        XCTAssertTrue(try store.remove(revised).isEmpty)
        XCTAssertNil(defaults.object(forKey: StreamPresetStore.key))
    }

    func testNameAndCountLimitsStillAllowConfirmedReplacement() throws {
        for name in ["", "  \t", "多\n行", String(repeating: "画", count: StreamPreset.maxNameLength + 1)] {
            XCTAssertThrowsError(try StreamPreset(name: name, style: StreamImage()))
        }
        let name = String(repeating: "画", count: StreamPreset.maxNameLength)
        XCTAssertNoThrow(try StreamPreset(name: name, style: StreamImage()))
        let store = StreamPresetStore(defaults: try isolatedDefaults())
        for index in 0..<StreamPresetStore.capacity {
            _ = try store.save(StreamPreset(name: "预设 \(index)", style: style()))
        }
        XCTAssertThrowsError(try store.save(StreamPreset(name: "超限", style: style()))) {
            XCTAssertEqual($0 as? StreamPresetError, .full)
        }
        let original = try XCTUnwrap(try store.read().first)
        let replacement = try StreamPreset(name: original.name, style: StreamImage())
        let updated = try store.save(replacement, replacing: original)
        XCTAssertEqual(updated.count, StreamPresetStore.capacity)
        XCTAssertEqual(updated.first, replacement)
    }

    func testRejectsIllegalGeometryAndNonFiniteValues() throws {
        for zoom in [CGFloat.nan, .infinity, 0.24, 4.01] {
            XCTAssertThrowsError(try StreamPreset(name: "缩放", style: StreamImage(zoom: zoom)))
        }
        for crop in [StreamCrop(x: -0.1), StreamCrop(y: 0.5), StreamCrop(width: 0),
                     StreamCrop(height: 0.009), StreamCrop(x: .infinity), StreamCrop(width: .nan)] {
            XCTAssertThrowsError(try StreamPreset(name: "选区", style: StreamImage(crop: crop)))
        }
        XCTAssertThrowsError(try StreamPreset(name: "旋转", style: StreamImage(rotation: 45)))
        let corner = StreamCrop(x: 0.99, y: 0.99, width: 0.01, height: 0.01)
        for zoom in [CGFloat(0.25), 4] {
            for angle in StreamImage.rotations {
                XCTAssertNoThrow(try StreamPreset(name: "边界", style: StreamImage(zoom: zoom, crop: corner, rotation: angle)))
            }
        }
    }

    func testUnsafeOrUnknownStorageCannotBeOverwritten() throws {
        let defaults = try isolatedDefaults()
        let store = StreamPresetStore(defaults: defaults)
        let preset = try StreamPreset(name: "新预设", style: style())
        let future = Data(#"{"version":42,"other":"unknown"}"#.utf8)
        for invalid in [future, Data("not json".utf8), Data(), Data(repeating: 0, count: 300_000)] {
            defaults.set(invalid, forKey: StreamPresetStore.key)
            XCTAssertThrowsError(try store.read()) {
                XCTAssertEqual($0 as? StreamPresetError, invalid == future ? .unsupportedVersion : .unreadable)
            }
            XCTAssertThrowsError(try store.save(preset))
            XCTAssertThrowsError(try store.remove(preset))
            XCTAssertEqual(defaults.data(forKey: StreamPresetStore.key), invalid)
        }
        defaults.set("其他格式", forKey: StreamPresetStore.key)
        XCTAssertThrowsError(try store.save(preset))
        XCTAssertEqual(defaults.string(forKey: StreamPresetStore.key), "其他格式")
    }

    func testStoredGeometryAndFilterRangesAreRecheckedOnLoad() throws {
        let defaults = try isolatedDefaults()
        let store = StreamPresetStore(defaults: defaults)
        let preset = try StreamPreset(name: "合法", style: style())
        let data = try JSONEncoder().encode(preset)
        let valid = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var invalid: [[String: Any]] = []
        for (key, value) in [("zoom", 5), ("rotation", 300)] {
            var entry = valid
            entry[key] = value
            invalid.append(entry)
        }
        for (key, value) in [("brightness", 1.2), ("pixellateScale", 2.5)] {
            var entry = valid
            var filters = try XCTUnwrap(entry["filters"] as? [String: Any])
            var values = try XCTUnwrap(filters["values"] as? [String: Any])
            values[key] = value
            filters["values"] = values
            entry["filters"] = filters
            invalid.append(entry)
        }
        var entries = invalid.map { [$0] }
        entries.append([valid, valid])
        for records in entries {
            let damaged = try JSONSerialization.data(withJSONObject: ["version": 1, "presets": records])
            defaults.set(damaged, forKey: StreamPresetStore.key)
            XCTAssertThrowsError(try store.read())
            XCTAssertThrowsError(try store.save(preset))
            XCTAssertEqual(defaults.data(forKey: StreamPresetStore.key), damaged)
        }
    }
}
