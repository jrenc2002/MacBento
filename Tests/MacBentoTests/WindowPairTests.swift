/**
 * [INPUT]: 内存窗口提供尺寸、写入故障与身份变化。合成的双屏区域覆盖奇数边长和负坐标。
 * [OUTPUT]: 验证双窗快捷键、分割、交换、预检、第二窗失败时撤回第一窗，以及成对还原的记录边界。
 * [POS]: Tiling 的双窗离线测试。使用正式 WindowPlacement 和 WindowHistory，不读取真实应用与窗口。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

@MainActor private final class PairWindow {
    typealias Change = WindowPlacement.Change
    let original: CGRect
    var frame: CGRect
    var writes: [Change] = []
    var validate: (Change) throws -> Void = { _ in }
    var intercept: (Change) throws -> Void = { _ in }

    init(_ frame: CGRect) {
        self.original = frame
        self.frame = frame
    }

    var placement: WindowPlacement {
        WindowPlacement(read: { self.frame }, checkWritable: validate) { change in
            self.writes.append(change)
            try self.intercept(change)
            switch change {
            case .position(let point): self.frame.origin = point
            case .size(let size): self.frame.size = size
            }
        }
    }
}

@MainActor private final class PairDesktop {
    let a = PairWindow(CGRect(x: -1100, y: 80, width: 650, height: 610))
    let b = PairWindow(CGRect(x: 125, y: 135, width: 850, height: 650))
    var screens = [
        CGRect(x: -1501, y: -101, width: 1501, height: 921),
        CGRect(x: 0, y: 32, width: 1440, height: 880)
    ]
    var history = WindowHistory<PairWindow>(matches: { $0 === $1 })
    var isCurrent: () throws -> Bool = { true }

    var frames: WindowPairFrames { WindowPairFrames(first: a.frame, second: b.frame) }

    func apply(_ action: WindowPairAction, reversed: Bool = false) throws {
        let pair = WindowPair(first: reversed ? b : a, second: reversed ? a : b,
                              placement: { $0.placement }, isCurrent: isCurrent)
        try pair.apply(action, screens: screens, gap: 7, history: &history)
    }
}

final class WindowPairTests: XCTestCase {
    func testEveryPairLayoutHasAnIndependentShortcut() throws {
        for action in WindowPairAction.allCases {
            let key = try XCTUnwrap(ShortcutAction(rawValue: action.rawValue))
            XCTAssertEqual(key.windowPair, action)
            XCTAssertTrue(key.title.hasSuffix(action.title))
            XCTAssertNil(key.windowTile)
            XCTAssertNil(key.captureAction)
        }
    }

    @MainActor func testEverySplitUsesFirstDisplayAndSharesRoundedBoundaries() async throws {
        for action in [WindowPairAction.sideBySide, .stacked, .wideLeft, .wideRight] {
            let desktop = PairDesktop()
            let area = desktop.screens[0]
            try desktop.apply(action)
            let first = desktop.a.frame, second = desktop.b.frame
            XCTAssertEqual(first.union(second), area.insetBy(dx: 7, dy: 7))
            XCTAssertEqual(desktop.frames, action.regions(in: area, gap: 7))
            if action == .stacked {
                XCTAssertEqual(second.minY - first.maxY, 7)
                XCTAssertEqual(first.width, second.width)
            } else {
                XCTAssertEqual(second.minX - first.maxX, 7)
                XCTAssertEqual(first.height, second.height)
            }
            if action == .wideLeft { XCTAssertGreaterThan(first.width, second.width) }
            if action == .wideRight { XCTAssertLessThan(first.width, second.width) }
        }
    }

    @MainActor func testSwapAndReversedFocusRestoreBothOriginalScreens() async throws {
        let desktop = PairDesktop()
        let original = desktop.frames
        try desktop.apply(.wideLeft)
        let split = desktop.frames
        try desktop.apply(.swap)
        XCTAssertEqual(desktop.a.frame, split.second)
        XCTAssertEqual(desktop.b.frame, split.first)
        try desktop.apply(.restore, reversed: true)
        XCTAssertEqual(desktop.frames, original)
        XCTAssertNil(desktop.history.original(desktop.a))
        XCTAssertNil(desktop.history.original(desktop.b))
    }

    @MainActor func testSwapUsesExistingRectanglesAcrossDisplaysWithoutChangingGap() async throws {
        let desktop = PairDesktop()
        try desktop.apply(.swap)
        XCTAssertEqual(desktop.a.frame, desktop.b.original)
        XCTAssertEqual(desktop.b.frame, desktop.a.original)
        try desktop.apply(.restore)
        XCTAssertEqual(desktop.a.frame, desktop.a.original)
        XCTAssertEqual(desktop.b.frame, desktop.b.original)
    }

    @MainActor func testSameWindowAndLostIdentityFailBeforeWriting() async {
        let desktop = PairDesktop()
        let pair = WindowPair(first: desktop.a, second: desktop.a, placement: { $0.placement }, isCurrent: { true })
        XCTAssertThrowsError(try pair.apply(.sideBySide, screens: desktop.screens, gap: 0, history: &desktop.history))
        desktop.isCurrent = { false }
        XCTAssertThrowsError(try desktop.apply(.wideRight))
        XCTAssertTrue(desktop.a.writes.isEmpty)
        XCTAssertTrue(desktop.b.writes.isEmpty)
    }

    @MainActor func testSecondWindowReadOnlyPreventsEitherWindowMoving() async {
        let desktop = PairDesktop()
        desktop.b.validate = { if case .size = $0 { throw CocoaError(.fileWriteNoPermission) } }
        XCTAssertThrowsError(try desktop.apply(.sideBySide))
        XCTAssertTrue(desktop.a.writes.isEmpty)
        XCTAssertTrue(desktop.b.writes.isEmpty)
        XCTAssertNil(desktop.history.original(desktop.a))
    }

    @MainActor func testFocusChangeAfterFirstWriteUndoesOnlyFirstWindow() async {
        let desktop = PairDesktop()
        var checks = 0
        desktop.isCurrent = {
            checks += 1
            return checks == 1
        }
        XCTAssertThrowsError(try desktop.apply(.stacked)) { error in
            XCTAssertEqual(error as? WindowPairError, .changed)
        }
        XCTAssertEqual(checks, 2)
        XCTAssertFalse(desktop.a.writes.isEmpty)
        XCTAssertTrue(desktop.b.writes.isEmpty)
        XCTAssertEqual(desktop.a.frame, desktop.a.original)
        XCTAssertNil(desktop.history.original(desktop.a))
    }

    @MainActor func testSecondWindowPartialWriteFailureRestoresBothAndPreservesPreviousPair() async throws {
        let desktop = PairDesktop()
        try desktop.apply(.wideLeft)
        let before = desktop.frames
        desktop.b.intercept = { if case .position = $0 { throw CocoaError(.fileWriteNoPermission) } }
        XCTAssertThrowsError(try desktop.apply(.stacked))
        XCTAssertEqual(desktop.frames, before)
        desktop.b.intercept = { _ in }
        try desktop.apply(.restore)
        XCTAssertEqual(desktop.a.frame, desktop.a.original)
        XCTAssertEqual(desktop.b.frame, desktop.b.original)
    }

    @MainActor func testManualMoveBeforeSecondWriteIsPreserved() async {
        let desktop = PairDesktop()
        let moved = desktop.b.frame.offsetBy(dx: 24, dy: 8)
        desktop.a.intercept = { [b = desktop.b] _ in b.frame = moved }
        XCTAssertThrowsError(try desktop.apply(.sideBySide))
        XCTAssertEqual(desktop.a.frame, desktop.a.original)
        XCTAssertTrue(desktop.b.writes.isEmpty)
        XCTAssertEqual(desktop.b.frame, moved)
    }

    @MainActor func testManualMoveDuringRollbackIsReportedWithoutOverwritingIt() async {
        let desktop = PairDesktop()
        let moved = desktop.a.frame.offsetBy(dx: 60, dy: 25)
        desktop.b.intercept = { [a = desktop.a] _ in
            a.frame = moved
            throw CocoaError(.fileWriteNoPermission)
        }
        XCTAssertThrowsError(try desktop.apply(.sideBySide)) { error in
            XCTAssertEqual(error as? WindowPairError, .rollback)
        }
        XCTAssertEqual(desktop.a.frame, moved)
        XCTAssertEqual(desktop.b.frame, desktop.b.original)
        XCTAssertNil(desktop.history.original(desktop.a))
    }

    @MainActor func testRestoreRejectsManualMovesAndUnrelatedPairs() async throws {
        let desktop = PairDesktop()
        try desktop.apply(.sideBySide)
        let split = desktop.frames
        desktop.b.frame.origin.y += 15
        let moved = desktop.frames
        XCTAssertThrowsError(try desktop.apply(.restore)) { error in
            XCTAssertEqual(error as? WindowPairError, .missing)
        }
        XCTAssertEqual(desktop.frames, moved)

        let other = PairWindow(desktop.b.original)
        desktop.history.recordPair(other, desktop.b, from: split, to: moved)
        XCTAssertThrowsError(try desktop.apply(.restore))
        XCTAssertEqual(desktop.frames, moved)
    }

    @MainActor func testRestoreKeepsRecordUntilOriginalDisplayReturns() async throws {
        let desktop = PairDesktop()
        try desktop.apply(.wideRight)
        let result = desktop.frames
        let unplugged = desktop.screens.removeLast()
        XCTAssertThrowsError(try desktop.apply(.restore)) { error in
            XCTAssertEqual(error as? WindowPairError, .disconnected)
        }
        XCTAssertEqual(desktop.frames, result)
        desktop.screens.append(unplugged)
        try desktop.apply(.restore)
        XCTAssertEqual(desktop.b.frame, desktop.b.original)
    }

    @MainActor func testAlreadyPlacedPartnerParticipatesInRestore() async throws {
        let desktop = PairDesktop()
        let target = try XCTUnwrap(WindowPairAction.sideBySide.regions(in: desktop.screens[0], gap: 7))
        desktop.a.frame = target.first
        try desktop.apply(.sideBySide)
        try desktop.apply(.restore)
        XCTAssertTrue(desktop.a.writes.isEmpty)
        XCTAssertEqual(desktop.b.frame, desktop.b.original)
    }

    @MainActor func testPairAtHistoryLimitPreservesEarliestPartnerOrigin() async {
        var log = WindowHistory<Int>(matches: ==)
        let desktop = PairDesktop()
        let start = desktop.frames
        let end = WindowPairFrames(first: start.second, second: start.first)
        for id in 1...20 { log.record(id, from: start.first, to: start.second) }
        log.recordPair(21, 1, from: start, to: end)
        XCTAssertEqual(log.original(1), start.first)
        XCTAssertNil(log.original(2))
        XCTAssertEqual(log.original(21), start.first)
    }
}
