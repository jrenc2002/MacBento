/**
 * [INPUT]: 合成网格内的点击和拖动、负坐标桌面、奇数尺寸与窗口历史。
 * [OUTPUT]: 验证单格、反向框选、边界、间距、跨屏选区和连续分屏还原。
 * [POS]: Tiling 的离线几何测试。使用逻辑点，不访问辅助功能或真实窗口。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class WindowGridTests: XCTestCase {
    private let preview = CGSize(width: 600, height: 400)
    private let screen = CGRect(x: -1581, y: -33, width: 1581, height: 877)

    private func grid(_ start: CGPoint, _ end: CGPoint? = nil, columns: Int = 6, rows: Int = 4) throws -> WindowGrid {
        try XCTUnwrap(WindowGrid(columns: columns, rows: rows, from: start, to: end ?? start, in: preview))
    }

    func testClickSelectsOneCellIncludingLastEdge() throws {
        let click = try grid(CGPoint(x: 200, y: 100))
        XCTAssertEqual(click.across, 2..<3)
        XCTAssertEqual(click.down, 1..<2)
        let last = try grid(CGPoint(x: 600, y: 400))
        XCTAssertEqual(last.across, 5..<6)
        XCTAssertEqual(last.down, 3..<4)
    }

    func testDragIncludesEndpointsInEitherDirection() throws {
        let top = CGPoint(x: 150, y: 10), bottom = CGPoint(x: 450, y: 250)
        let selection = try grid(top, bottom)
        XCTAssertEqual(selection, try grid(bottom, top))
        XCTAssertEqual(selection, try grid(CGPoint(x: 450, y: 10), CGPoint(x: 150, y: 250)))
        XCTAssertEqual(selection.across, 1..<5)
        XCTAssertEqual(selection.down, 0..<3)
    }

    func testReleaseOutsideClampsToGridAndKeepsOuterGapOnly() throws {
        let selection = try grid(CGPoint(x: 595, y: 395), CGPoint(x: -250, y: -100), columns: 12, rows: 12)
        XCTAssertEqual(selection.target(for: screen, screens: [screen], gap: 8), screen.insetBy(dx: 8, dy: 8))
        let other = try grid(.zero, CGPoint(x: 800, y: 650), columns: 12, rows: 12)
        XCTAssertEqual(other, selection)
    }

    func testGridAndPresetsShareCutsOnOddSizedScreens() throws {
        let left = try grid(.zero, CGPoint(x: 299, y: 399))
        let corner = try grid(CGPoint(x: 300, y: 200), CGPoint(x: 600, y: 400))
        let lastTwo = try grid(CGPoint(x: 200, y: 0), CGPoint(x: 600, y: 400))
        for gap in [CGFloat(0), 1, 8, 31, 32] {
            for (selection, tile) in [(left, WindowTile.tileLeft), (corner, .tileBottomRight), (lastTwo, .tileLastTwo)] {
                XCTAssertEqual(selection.target(for: screen, screens: [screen], gap: gap),
                               tile.target(for: screen, screens: [screen], gap: gap))
            }
        }
    }

    func testAdjacentSelectionsKeepOneGapOnBothAxes() throws {
        for count in WindowGrid.limits {
            let first = try grid(.zero, columns: count, rows: count)
            let next = try grid(CGPoint(x: 900 / CGFloat(count), y: 600 / CGFloat(count)), columns: count, rows: count)
            let start = try XCTUnwrap(first.target(for: screen, screens: [screen], gap: 9))
            let end = try XCTUnwrap(next.target(for: screen, screens: [screen], gap: 9))
            XCTAssertEqual(end.minX - start.maxX, 9)
            XCTAssertEqual(end.minY - start.maxY, 9)
        }
    }

    func testInvalidDimensionsAndOffscreenWindowProduceNoTarget() throws {
        func select(_ columns: Int, _ rows: Int, _ start: CGPoint, _ size: CGSize) -> WindowGrid? {
            WindowGrid(columns: columns, rows: rows, from: start, to: .zero, in: size)
        }
        XCTAssertNil(select(1, 6, .zero, preview))
        XCTAssertNil(select(2, 13, .zero, preview))
        XCTAssertNil(select(2, 2, .zero, .zero))
        XCTAssertNil(select(2, 2, CGPoint(x: -1, y: 0), preview))
        XCTAssertNil(select(2, 2, CGPoint(x: CGFloat.nan, y: 0), preview))
        XCTAssertNil(WindowGrid(columns: 2, rows: 2, from: .zero, to: CGPoint(x: 0, y: CGFloat.infinity), in: preview))
        let selection = try grid(.zero, columns: 12, rows: 12)
        let tiny = CGRect(x: 0, y: 0, width: 100, height: 100)
        XCTAssertNil(selection.target(for: tiny, screens: [tiny], gap: 32))
        XCTAssertNil(selection.target(for: screen, screens: [screen], gap: .nan))
        XCTAssertNil(selection.target(for: screen, screens: [tiny], gap: 0))
    }

    @MainActor func testLargestIntersectionAndRestoreAcrossPresetAndGrid() async throws {
        let right = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let screens = [screen, right]
        let original = CGRect(x: -100, y: 40, width: 600, height: 500)
        let selection = try grid(.zero, columns: 2, rows: 2)
        let first = try XCTUnwrap(selection.target(for: original, screens: screens, gap: 0))
        XCTAssertEqual(first, CGRect(x: 0, y: 0, width: 720, height: 450))
        let moved = try XCTUnwrap(WindowTile.tilePrevious.target(for: first, screens: screens, gap: 0))
        let last = try XCTUnwrap(selection.target(for: moved, screens: screens, gap: 12))
        XCTAssertTrue(screen.contains(last))
        var history = WindowHistory<Int>(matches: ==)
        history.record(1, from: original, to: first)
        history.record(1, from: first, to: moved)
        history.record(1, from: moved, to: last)
        XCTAssertEqual(history.original(1), original)
    }
}
