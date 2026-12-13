/**
 * [INPUT]: 合成两块有菜单栏与程序坞的相邻屏、窗口移动、修饰键和隔离偏好。
 * [OUTPUT]: 验证边角命中、跨屏取向、选中文字与缩放拒绝、释放复核和初始位置还原。
 * [POS]: 拖动分屏的离线测试。不注册系统鼠标监听，不读取或改动真实窗口。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import XCTest
@testable import MacBento

final class WindowSnapTests: XCTestCase {
    private let main = WindowSnap.Desktop(id: 1, frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                          visible: CGRect(x: 0, y: 24, width: 1440, height: 820))
    private let left = WindowSnap.Desktop(id: 2, frame: CGRect(x: -1280, y: -120, width: 1280, height: 800),
                                          visible: CGRect(x: -1220, y: -96, width: 1220, height: 776))
    private let source = CGRect(x: 350, y: 200, width: 500, height: 320)
    private let start = CGPoint(x: 435, y: 222)
    private let destination = CGPoint(x: 1420, y: 396)

    private func drag() throws -> WindowSnap {
        try XCTUnwrap(WindowSnap(window: source, pointer: start, desktops: [main, left], gap: 12))
    }

    private func moved(to point: CGPoint) -> CGRect {
        source.offsetBy(dx: point.x - start.x, dy: point.y - start.y)
    }

    func testAllEdgesAndCornersRespectWorkspaceAndGap() throws {
        let motion = try drag()
        let hits: [(CGPoint, WindowTile)] = [
            (CGPoint(x: 20, y: 400), .tileLeft), (destination, .tileRight),
            (CGPoint(x: 800, y: 40), .tileTop), (CGPoint(x: 800, y: 830), .tileBottom),
            (CGPoint(x: 1, y: 68), .tileTopLeft), (CGPoint(x: 1410, y: 44), .tileTopRight),
            (CGPoint(x: 40, y: 843), .tileBottomLeft), (CGPoint(x: 1439, y: 899), .tileBottomRight)
        ]
        for (point, tile) in hits {
            let target = try XCTUnwrap(motion.target(at: point))
            XCTAssertEqual(target.tile, tile)
            XCTAssertEqual(target.rect, tile.region(in: main.visible, window: source, gap: 12))
            XCTAssertTrue(main.visible.insetBy(dx: 12, dy: 12).contains(target.rect))
        }
        XCTAssertNil(motion.target(at: CGPoint(x: 25, y: 300)))
        XCTAssertNil(motion.target(at: CGPoint(x: 1500, y: 10)))
    }

    func testSharedBoundaryBelongsToTheScreenUnderThePointer() throws {
        let motion = try drag()
        let before = try XCTUnwrap(motion.target(at: CGPoint(x: -1, y: 400)))
        XCTAssertEqual(before.id, 2)
        XCTAssertEqual(before.tile, .tileRight)
        XCTAssertTrue(left.visible.contains(before.rect))
        let after = try XCTUnwrap(motion.target(at: CGPoint(x: 0, y: 400)))
        XCTAssertEqual(after.id, 1)
        XCTAssertEqual(after.tile, .tileLeft)
        XCTAssertEqual(motion.target(at: CGPoint(x: -1250, y: -98))?.tile, .tileTopLeft)
    }

    func testCannotStartOutsideTheWindowOrOnAmbiguousDesktop() {
        let overlaid = WindowSnap.Desktop(id: 3, frame: main.frame, visible: main.visible)
        for screens in [[], [left], [main, main], [main, overlaid]] {
            XCTAssertNil(WindowSnap(window: source, pointer: start, desktops: screens, gap: 12))
        }
        XCTAssertNil(WindowSnap(window: source, pointer: .zero, desktops: [main], gap: 12))
        XCTAssertNil(WindowSnap(window: source, pointer: start, desktops: [main], gap: .nan))
    }

    func testSelectionResizeAndIndependentMovementDoNotCountAsMovingAWindow() throws {
        let motion = try drag()
        let dropped = moved(to: destination)
        XCTAssertTrue(motion.followsPointer(dropped, at: destination))
        XCTAssertFalse(motion.followsPointer(source, at: destination))
        XCTAssertFalse(motion.followsPointer(dropped.insetBy(dx: 1, dy: 1), at: destination))
        XCTAssertFalse(motion.followsPointer(dropped.offsetBy(dx: -30, dy: 0), at: destination))
        XCTAssertFalse(motion.followsPointer(source.offsetBy(dx: 1, dy: 1), at: start))
        let top = CGPoint(x: 435, y: 6)
        var clamped = moved(to: top)
        clamped.origin.y = main.visible.minY
        XCTAssertTrue(motion.followsPointer(clamped, at: top))
        XCTAssertFalse(motion.followsPointer(clamped.offsetBy(dx: 32, dy: 0), at: top))
    }

    func testDropNeedsTheSamePreviewGapAndDesktopIdentity() throws {
        let motion = try drag()
        let preview = try XCTUnwrap(motion.target(at: destination))
        let screens = [main, left]
        func release(_ shown: WindowSnap.Target?, screens: [WindowSnap.Desktop], gap: CGFloat = 12) -> WindowSnap.Target? {
            motion.released(at: destination, preview: shown, frame: moved(to: destination), desktops: screens, gap: gap)
        }
        XCTAssertEqual(release(preview, screens: screens), preview)
        XCTAssertNil(release(nil, screens: screens))
        XCTAssertNil(release(motion.target(at: .zero), screens: screens))
        XCTAssertNil(release(preview, screens: screens, gap: 4))
        XCTAssertNil(release(preview, screens: [main]))
        let replaced = WindowSnap.Desktop(id: 8, frame: main.frame, visible: main.visible)
        XCTAssertNil(release(preview, screens: [replaced, left]))
    }

    @MainActor func testShiftIsExplicitAndASecondModifierCancels() async {
        XCTAssertTrue(WindowSnapSession.accepts(.shift))
        XCTAssertTrue(WindowSnapSession.accepts([.capsLock, .shift]))
        for flags: NSEvent.ModifierFlags in [[], .control, .option, [.shift, .command], [.shift, .option], [.control, .shift]] {
            XCTAssertFalse(WindowSnapSession.accepts(flags))
        }
    }

    @MainActor func testDisabledByDefaultAndShutdownPreservesPreference() async throws {
        let name = "WindowSnap.Tests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertFalse(WindowSnapSession(defaults: defaults).enabled)
        defaults.set(true, forKey: WindowSnapSession.key)
        let session = WindowSnapSession(defaults: defaults)
        XCTAssertTrue(session.enabled)
        session.shutdown()
        XCTAssertTrue(defaults.bool(forKey: WindowSnapSession.key))
        session.setEnabled(false)
        XCTAssertFalse(defaults.bool(forKey: WindowSnapSession.key))
    }

    @MainActor func testUndoUsesThePositionBeforeTheDragAndSkipsNativeTiling() async throws {
        let target = try XCTUnwrap(drag().target(at: destination))
        let dropped = moved(to: destination)
        var current = dropped
        var history = WindowHistory<Int>(matches: ==)
        let placement = WindowPlacement(read: { current }, checkWritable: { _ in }) {
            switch $0 {
            case .size(let value): current.size = value
            case .position(let value): current.origin = value
            }
        }
        let apply = try placement.prepare(target.rect, from: dropped)
        current = source
        XCTAssertThrowsError(try apply())
        XCTAssertEqual(current, source)
        current = dropped
        history.record(1, from: source, to: try apply())
        XCTAssertEqual(current, target.rect)
        XCTAssertEqual(history.original(1), source)
    }
}
