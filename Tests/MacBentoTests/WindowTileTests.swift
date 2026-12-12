/**
 * [INPUT]: 奇数尺寸、负坐标、竖屏和合成窗口。
 * [OUTPUT]: 核对跨屏坐标、分割余数、边距、不可见目标和还原边界。
 * [POS]: 只验证分屏几何。不打开窗口，不查询权限。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class WindowTileTests: XCTestCase {
    let area = CGRect(x: -1581, y: 33, width: 1581, height: 877)
    let window = CGRect(x: -701, y: 60, width: 618, height: 400)

    func testTopEdgeAcrossVerticalAndNegativeDisplays() {
        let upper = CGRect(x: -1440, y: 900, width: 1440, height: 870)
        XCTAssertEqual(WindowTile.topDown(upper, primaryTop: 900), CGRect(x: -1440, y: -870, width: 1440, height: 870))
        let lower = CGRect(x: 0, y: -1120, width: 1920, height: 1080)
        XCTAssertEqual(WindowTile.topDown(lower, primaryTop: 900).minY, 940)
    }

    func testNoDeadPixelsAndSymmetricGaps() throws {
        for gap in [CGFloat(0), 1, 8, 15, 32] {
            func rect(_ tile: WindowTile) throws -> CGRect {
                try XCTUnwrap(tile.target(for: window, screens: [area], gap: gap))
            }
            let box = area.insetBy(dx: gap, dy: gap)
            for pair: (WindowTile, WindowTile) in [(.tileLeft, .tileRight), (.tileFirst, .tileLastTwo),
                                                    (.tileFirstTwo, .tileLast)] {
                let left = try rect(pair.0), right = try rect(pair.1)
                XCTAssertEqual(left.union(right), box)
                XCTAssertEqual(right.minX - left.maxX, gap)
            }
            let mid = try rect(.tileMiddle)
            XCTAssertEqual(try mid.minX - rect(.tileFirst).maxX, gap)
            XCTAssertEqual(try rect(.tileLast).minX - mid.maxX, gap)
            let tl = try rect(.tileTopLeft), br = try rect(.tileBottomRight)
            XCTAssertEqual(tl.union(br), box)
            XCTAssertEqual(try rect(.tileTopRight).minX - tl.maxX, gap)
            XCTAssertEqual(try rect(.tileBottomLeft).minY - tl.maxY, gap)
            XCTAssertEqual(try rect(.tileTop).union(rect(.tileBottom)), box)
            XCTAssertEqual(try rect(.tileBottom).minY - rect(.tileTop).maxY, gap)
        }
    }

    func testCenterPreservesSizeAndFitsOversizedWindow() throws {
        let result = try XCTUnwrap(WindowTile.tileCenter.target(for: window, screens: [area], gap: 8))
        XCTAssertEqual(window.size, result.size)
        XCTAssertEqual(result.midX, area.midX, accuracy: 0.5)
        XCTAssertEqual(result.midY, area.midY, accuracy: 0.5)
        let giant = area.insetBy(dx: -200, dy: -100)
        XCTAssertEqual(WindowTile.tileCenter.target(for: giant, screens: [area], gap: 8),
                       WindowTile.tileMaximize.target(for: window, screens: [area], gap: 8))
    }

    func testMoveFollowsLargestIntersectionAndWraps() {
        let second = CGRect(x: 0, y: -400, width: 1000, height: 800)
        let third = CGRect(x: 0, y: 400, width: 1200, height: 900)
        let screens = [area, second, third]
        let top = CGRect(x: 0, y: -400, width: 1000, height: 400)
        XCTAssertEqual(WindowTile.tileNext.target(for: top, screens: screens, gap: 8),
                       CGRect(x: 0, y: 400, width: 1200, height: 450))
        XCTAssertEqual(WindowTile.tilePrevious.target(for: area, screens: screens, gap: 0), third)
        XCTAssertEqual(WindowTile.tileNext.target(for: third, screens: screens, gap: 0), area)
        XCTAssertEqual(WindowTile.containing(CGRect(x: -200, y: 54, width: 760, height: 182), in: screens), 1)
    }

    func testInvalidInputsAndCommands() {
        XCTAssertNil(WindowTile.tileNext.target(for: window, screens: [area], gap: 0))
        XCTAssertNil(WindowTile.tileRestore.target(for: window, screens: [area], gap: 0))
        XCTAssertNil(WindowTile.tileMaximize.target(for: .zero, screens: [area], gap: 0))
        XCTAssertNil(WindowTile.tileCenter.target(for: area.offsetBy(dx: 8000, dy: 0), screens: [area], gap: 0))
        XCTAssertNil(WindowTile.tileLeft.target(for: window, screens: [area], gap: .nan))
        XCTAssertNil(WindowTile.tileLeft.region(in: CGRect(x: 0, y: 0, width: 75, height: 75), window: window, gap: 32))
        XCTAssertEqual(WindowTile.groups.flatMap(\.tiles), WindowTile.allCases)
    }
}
