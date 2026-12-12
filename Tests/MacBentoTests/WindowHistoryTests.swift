/**
 * [INPUT]: 模拟窗口身份、连续分屏、手动移动和历史容量。
 * [OUTPUT]: 验证还原起点、窗口隔离与有限记录。
 * [POS]: 分屏历史的内存测试。不会改变桌面。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class WindowHistoryTests: XCTestCase {
    let first = CGRect(x: 70, y: 33, width: 800, height: 610)
    let left = CGRect(x: 0, y: 33, width: 720, height: 800)
    let right = CGRect(x: 720, y: 33, width: 720, height: 800)

    @MainActor func testMovesAreIndependentAndRestoreFirstFrame() async {
        var log = WindowHistory<Int>(matches: ==)
        log.record(1, from: first, to: left)
        log.record(2, from: right, to: left)
        log.record(1, from: left, to: right)
        log.record(1, from: right, to: right)
        XCTAssertEqual(log.original(1), first)
        XCTAssertEqual(log.original(2), right)
        log.remove(1)
        XCTAssertNil(log.original(1))
        XCTAssertEqual(log.original(2), right)
    }

    @MainActor func testManualMoveStartsNewHistoryAndCapsRetainedWindows() async {
        var log = WindowHistory<Int>(matches: ==)
        log.record(1, from: first, to: right)
        log.record(1, from: left, to: right)
        XCTAssertEqual(log.original(1), left)
        for id in 2...21 { log.record(id, from: first, to: right) }
        XCTAssertNil(log.original(1))
        XCTAssertEqual(log.original(2), first)
    }
}
