/**
 * [INPUT]: 合成桌面、分屏位置与内存窗口。
 * [OUTPUT]: 验证窗口微调的方向、步长、贴边缩放、间距和连续还原。
 * [POS]: 分屏的离线测试。只在内存中定位窗口，不访问辅助功能。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class TilingStepTests: XCTestCase {
    private let screen = CGRect(x: -1581, y: -33, width: 1581, height: 877)
    private let floating = CGRect(x: -1061, y: 120, width: 545, height: 381)

    func testFloatingResizePreservesCenterAndRoundTripsEachDistance() throws {
        for distance in WindowStep.Distance.allCases {
            let larger = try XCTUnwrap(WindowStep.grow.target(for: floating, screens: [screen], gap: 8, distance: distance))
            let half = CGFloat(distance.rawValue) / 2
            XCTAssertEqual(larger, floating.insetBy(dx: -half, dy: -half))
            XCTAssertEqual(WindowStep.shrink.target(for: larger, screens: [screen], gap: 8, distance: distance), floating)
        }
    }

    func testNudgeUsesTopDownCoordinatesAndPreservesSize() {
        let vectors: [(WindowStep, CGFloat, CGFloat)] = [
            (.left, -1, 0), (.right, 1, 0), (.up, 0, -1), (.down, 0, 1)
        ]
        for distance in WindowStep.Distance.allCases {
            let delta = CGFloat(distance.rawValue)
            for (step, x, y) in vectors {
                let result = step.target(for: floating, screens: [screen], gap: 16, distance: distance)
                XCTAssertEqual(result, floating.offsetBy(dx: x * delta, dy: y * delta))
            }
        }
    }

    func testEachEdgeKeepsTheGapAndStopsFurtherNudges() throws {
        let area = screen.insetBy(dx: 13, dy: 13)
        let edges: [(WindowStep, WindowStep, CGFloat, CGFloat)] = [
            (.alignLeft, .left, area.minX, floating.minY),
            (.alignRight, .right, area.maxX - floating.width, floating.minY),
            (.alignTop, .up, floating.minX, area.minY),
            (.alignBottom, .down, floating.minX, area.maxY - floating.height)
        ]
        for (align, move, x, y) in edges {
            let result = try XCTUnwrap(align.target(for: floating, screens: [screen], gap: 13, distance: .fine))
            XCTAssertEqual(result, CGRect(origin: CGPoint(x: x, y: y), size: floating.size))
            XCTAssertEqual(move.target(for: result, screens: [screen], gap: 13, distance: .coarse), result)
            let near = result.offsetBy(dx: x == area.minX ? 3 : x == floating.minX ? 0 : -3,
                                       dy: y == area.minY ? 3 : y == floating.minY ? 0 : -3)
            XCTAssertEqual(move.target(for: near, screens: [screen], gap: 13, distance: .fine), result)
        }
    }

    func testCornerKeepsBothEdgesAndMaximizedWindowShrinksFromCenter() throws {
        let area = screen.insetBy(dx: 10, dy: 10)
        for tile in [WindowTile.tileTopLeft, .tileTopRight, .tileBottomLeft, .tileBottomRight] {
            let corner = try XCTUnwrap(tile.target(for: floating, screens: [screen], gap: 10))
            let result = try XCTUnwrap(WindowStep.grow.target(for: corner, screens: [screen], gap: 10, distance: .normal))
            XCTAssertEqual(result.size, CGSize(width: corner.width + 32, height: corner.height + 32))
            XCTAssertEqual(result.minX == area.minX ? result.minX : result.maxX,
                           corner.minX == area.minX ? corner.minX : corner.maxX)
            XCTAssertEqual(result.minY == area.minY ? result.minY : result.maxY,
                           corner.minY == area.minY ? corner.minY : corner.maxY)
            XCTAssertEqual(WindowStep.shrink.target(for: result, screens: [screen], gap: 10, distance: .normal), corner)
        }
        let smaller = try XCTUnwrap(WindowStep.shrink.target(for: area, screens: [screen], gap: 10, distance: .normal))
        XCTAssertEqual(smaller, area.insetBy(dx: 16, dy: 16))
        XCTAssertEqual(WindowStep.grow.target(for: smaller, screens: [screen], gap: 10, distance: .coarse), area)
    }

    func testStraddlingWindowStaysOnLargerIntersection() throws {
        let second = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let window = CGRect(x: -320, y: 100, width: 500, height: 350)
        let result = try XCTUnwrap(WindowStep.right.target(for: window, screens: [second, screen], gap: 7, distance: .coarse))
        XCTAssertEqual(result, CGRect(x: -507, y: 100, width: 500, height: 350))
    }

    func testInvalidOrOversizedMoveCannotSilentlyResizeWindow() {
        XCTAssertNil(WindowStep.up.target(for: floating, screens: [], gap: 0, distance: .normal))
        XCTAssertNil(WindowStep.down.target(for: floating, screens: [screen], gap: .nan, distance: .normal))
        XCTAssertNil(WindowStep.left.target(for: screen, screens: [screen], gap: 32, distance: .normal))
        XCTAssertNil(WindowStep.grow.target(for: screen, screens: [screen], gap: 32, distance: .normal))
        let tiny = CGRect(x: -100, y: 500, width: 40, height: 40)
        XCTAssertNil(WindowStep.shrink.target(for: tiny, screens: [screen], gap: 0, distance: .coarse))
    }

    @MainActor func testManualMoveBetweenCalculationAndWriteWins() async throws {
        let next = try XCTUnwrap(WindowStep.right.target(for: floating, screens: [screen], gap: 8, distance: .normal))
        var current = floating
        let placement = WindowPlacement(read: { current }, checkWritable: { _ in }, write: { _ in
            XCTFail("不应覆盖用户移动后的位置")
        })
        let commit = try placement.prepare(next, from: floating)
        current.origin.y += 3
        XCTAssertThrowsError(try commit())
    }

    @MainActor func testFixedWindowNudgesAfterTilingAndRestoresOriginal() async throws {
        let corner = try XCTUnwrap(WindowTile.tileTopLeft.target(for: floating, screens: [screen], gap: 8))
        var rect = corner
        let placement = WindowPlacement(read: { rect }, checkWritable: { change in
            if case .size = change { XCTFail("移动不应要求调整窗口大小") }
        }, write: { change in
            if case .position(let point) = change { rect.origin = point }
        })
        var history = WindowHistory<Int>(matches: ==)
        history.record(1, from: floating, to: corner)
        for step in [WindowStep.right, .down, .alignBottom, .alignRight, .right] {
            let start = rect
            let next = try XCTUnwrap(step.target(for: start, screens: [screen], gap: 8, distance: .normal))
            let commit = try placement.prepare(next, from: start)
            history.record(1, from: start, to: try commit())
        }
        XCTAssertEqual(rect.maxX, screen.maxX - 8)
        XCTAssertEqual(rect.maxY, screen.maxY - 8)
        XCTAssertEqual(history.original(1), floating)
    }
}
