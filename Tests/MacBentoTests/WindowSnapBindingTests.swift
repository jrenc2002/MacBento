/**
 * [INPUT]: 合成跨屏手势、命名网格与独立的 UserDefaults。
 * [OUTPUT]: 验证八个区域的预览与落点一致、禁用、替换、删除、还原默认和存档保护。
 * [POS]: 拖动分屏的离线测试。只计算坐标，不注册监听或访问真实窗口。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class WindowSnapBindingTests: XCTestCase {
    private let main = WindowSnap.Desktop(id: 1, frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                          visible: CGRect(x: 0, y: 24, width: 1440, height: 820))
    private let left = WindowSnap.Desktop(id: 2, frame: CGRect(x: -1280, y: -120, width: 1280, height: 800),
                                          visible: CGRect(x: -1220, y: -96, width: 1220, height: 776))
    private let source = CGRect(x: 340, y: 200, width: 480, height: 240)
    private let start = CGPoint(x: 400, y: 214)

    private func isolatedDefaults() throws -> UserDefaults {
        let suite = "MacBentoTests.SnapBindings." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return defaults
    }

    private func preset(_ name: String = "中间两列", columns: Int = 4) throws -> WindowPreset {
        let grid = try XCTUnwrap(WindowGrid(columns: columns, rows: 4, from: CGPoint(x: 200, y: 0),
                                            to: CGPoint(x: 599, y: 399), in: CGSize(width: 800, height: 400)))
        return try WindowPreset(name: name, grid: grid)
    }

    private func drag(_ bindings: WindowSnapBinding.Map) throws -> WindowSnap {
        try XCTUnwrap(WindowSnap(window: source, pointer: start, desktops: [main, left], gap: 11,
                                 bindings: bindings))
    }

    func testAllEightAreasHaveIndependentTargetsAndCanBeDisabled() throws {
        let hits: [(WindowTile, CGPoint)] = [
            (.tileLeft, CGPoint(x: 5, y: 400)), (.tileRight, CGPoint(x: 1420, y: 396)),
            (.tileTop, CGPoint(x: 800, y: 40)), (.tileBottom, CGPoint(x: 800, y: 830)),
            (.tileTopLeft, CGPoint(x: 1, y: 68)), (.tileTopRight, CGPoint(x: 1410, y: 44)),
            (.tileBottomLeft, CGPoint(x: 40, y: 843)), (.tileBottomRight, CGPoint(x: 1439, y: 899))
        ]
        let saved = try preset()
        for (area, point) in hits {
            let bound = try drag([area: .preset(saved)])
            let disabled = try drag([area: .disabled])
            let result = try XCTUnwrap(bound.target(at: point))
            XCTAssertEqual(result.tile, area)
            XCTAssertEqual(result.title, saved.name)
            XCTAssertEqual(result.rect, saved.grid.target(for: source, screens: [main.visible], gap: 11))
            XCTAssertNil(disabled.target(at: point))
            for (other, nearby) in hits where other != area {
                let expected = other.region(in: main.visible, window: source, gap: 11)
                XCTAssertEqual(bound.target(at: nearby)?.rect, expected)
                XCTAssertEqual(disabled.target(at: nearby)?.rect, expected)
            }
        }
    }

    func testPresetUsesPointerDisplayAndCommitRejectsStalePreview() throws {
        let saved = try preset()
        let bindings: WindowSnapBinding.Map = [.tileRight: .preset(saved)]
        let motion = try drag(bindings)
        let point = CGPoint(x: -1, y: 360)
        let target = try XCTUnwrap(motion.target(at: point))
        XCTAssertEqual(target.id, left.id)
        XCTAssertEqual(target.rect, saved.grid.target(for: left.visible, screens: [left.visible], gap: 11))
        let drop = source.offsetBy(dx: point.x - start.x, dy: point.y - start.y)
        func release(_ current: WindowSnapBinding.Map) -> WindowSnap.Target? {
            motion.released(at: point, preview: target, frame: drop, desktops: [main, left], gap: 11, bindings: current)
        }
        XCTAssertEqual(release(bindings), target)
        XCTAssertNil(release([:]))
        XCTAssertNil(release([.tileRight: .disabled]))
        XCTAssertNil(release([.tileRight: .preset(try preset("同一选区"))]))
        XCTAssertNil(release([.tileRight: .preset(try preset(columns: 3))]))
    }

    @MainActor func testSaveReplaceRemoveAndResetKeepReferencesConsistent() async throws {
        let defaults = try isolatedDefaults()
        let store = WindowPresetStore(defaults: defaults)
        XCTAssertEqual(try store.bindings(), [:])
        let original = try preset("Writer")
        let other = try preset("音乐")
        _ = try store.save(original)
        _ = try store.save(other)
        XCTAssertEqual(try store.bindings(), [:])
        let initial: WindowSnapBinding.Map = [.tileLeft: .preset(original), .tileTop: .disabled,
                                              .tileTopRight: .preset(original), .tileRight: .preset(other)]
        try store.saveBindings(initial, replacing: [:])
        XCTAssertEqual(try WindowPresetStore(defaults: defaults).bindings(), initial)
        let replacement = try preset("writer", columns: 3)
        _ = try store.save(replacement, replacing: original)
        XCTAssertEqual(try store.bindings()[.tileLeft], .preset(replacement))
        XCTAssertEqual(try store.bindings()[.tileTopRight], .preset(replacement))
        XCTAssertThrowsError(try store.saveBindings([:], replacing: initial))
        _ = try store.remove(replacement)
        _ = try store.save(original)
        let after: WindowSnapBinding.Map = [.tileLeft: .disabled, .tileTop: .disabled,
                                           .tileTopRight: .disabled, .tileRight: .preset(other)]
        XCTAssertEqual(try store.bindings(), after)
        try store.saveBindings([:], replacing: after)
        XCTAssertEqual(try store.bindings(), [:])
        XCTAssertEqual(try store.read(), [other, original])
        XCTAssertNil(defaults.object(forKey: WindowSnapSession.key))
    }

    func testDisabledAreaNeedsNoPresetAndResetRemovesLastPreference() throws {
        let defaults = try isolatedDefaults()
        let store = WindowPresetStore(defaults: defaults)
        try store.saveBindings([.tileTop: .disabled], replacing: [:])
        let saved = try preset()
        _ = try store.save(saved)
        _ = try store.remove(saved)
        XCTAssertEqual(try store.bindings(), [.tileTop: .disabled])
        try store.saveBindings([:], replacing: [.tileTop: .disabled])
        XCTAssertNil(defaults.object(forKey: WindowPresetStore.key))
    }

    func testStaleSelectionAndMalformedBindingCannotOverwriteSavedData() throws {
        let defaults = try isolatedDefaults()
        let store = WindowPresetStore(defaults: defaults)
        let saved = try preset()
        XCTAssertThrowsError(try store.saveBindings([.tileLeft: .preset(saved)], replacing: [:]))
        XCTAssertThrowsError(try store.saveBindings([.tileMaximize: .disabled], replacing: [:]))
        _ = try store.save(saved)
        XCTAssertThrowsError(try store.saveBindings([.tileTop: .preset(preset(columns: 3))], replacing: [:]))
        for binding in [["tileLeft": "missing"], ["tileNext": ""]] {
            let data = try JSONSerialization.data(withJSONObject: ["version": 1, "presets": [], "bindings": binding])
            defaults.set(data, forKey: WindowPresetStore.key)
            XCTAssertThrowsError(try store.bindings())
            XCTAssertThrowsError(try store.saveBindings([:], replacing: [:]))
            XCTAssertThrowsError(try store.save(saved))
            XCTAssertEqual(defaults.data(forKey: WindowPresetStore.key), data)
        }
    }
}
