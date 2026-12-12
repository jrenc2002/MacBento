/**
 * [INPUT]: 合成辅助功能属性与内存窗口。可模拟跨屏限宽、只读属性和写入中断。
 * [OUTPUT]: 验证全屏窗口的只读选屏、分屏写入资格、最小尺寸、补写和失败还原。
 * [POS]: Tiling 系统边界的离线测试。在内存中按窗口交叠面积选屏，不访问真实桌面。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import ApplicationServices
import XCTest
@testable import MacBento

@MainActor private final class SimulatedWindow {
    typealias Change = WindowPlacement.Change
    let original = CGRect(x: 120, y: 80, width: 800, height: 600)
    let target = CGRect(x: -1600, y: -150, width: 1200, height: 900)
    lazy var rect = original
    var writes: [Change] = []
    var validate: (Change) throws -> Void = { _ in }
    var intercept: (Change) throws -> Change = { $0 }

    func apply(_ target: CGRect) throws -> CGRect {
        try WindowPlacement(read: { self.rect }, checkWritable: validate) { change in
            self.writes.append(change)
            switch try self.intercept(change) {
            case .size(let value): self.rect.size = value
            case .position(let value): self.rect.origin = value
            }
        }.apply(target)
    }
}

final class WindowAccessTests: XCTestCase {
    @MainActor private func attributes(_ rect: CGRect) throws -> [AnyObject] {
        let point = try WindowPlacement.Change.position(rect.origin).encode()
        let size = try WindowPlacement.Change.size(rect.size).encode()
        return [kAXWindowRole as NSString, kAXStandardWindowSubrole as NSString,
                NSNumber(value: false), NSNumber(value: false), point, size]
    }

    @MainActor func testDecodeGlobalCoordinatesAndOptionalState() async throws {
        let frame = SimulatedWindow().target
        var values = try attributes(frame)
        XCTAssertEqual(try WindowAccess.decode(values), frame)
        var unsupported = AXError.attributeUnsupported
        values[1] = NSNull()
        values[3] = try XCTUnwrap(AXValueCreate(.axError, &unsupported))
        XCTAssertEqual(try WindowAccess.decode(values), frame)
        var timeout = AXError.cannotComplete
        values[3] = try XCTUnwrap(AXValueCreate(.axError, &timeout))
        XCTAssertThrowsError(try WindowAccess.decode(values))
    }

    @MainActor func testRejectsWrongRoleStateAndInvalidGeometry() async throws {
        let input = try attributes(SimulatedWindow().original)
        let failures: [(Int, AnyObject)] = [
            (0, kAXSheetRole as NSString), (1, kAXDialogSubrole as NSString),
            (2, NSNumber(value: true)), (3, NSNumber(value: true)), (4, NSNull()), (5, input[4])
        ]
        for (index, replacement) in failures {
            var values = input
            values[index] = replacement
            XCTAssertThrowsError(try WindowAccess.decode(values))
        }
        XCTAssertThrowsError(try WindowAccess.decode([]))
        XCTAssertThrowsError(try WindowAccess.decode(attributes(.zero)))
    }

    @MainActor func testFullScreenReadOnlySelectionAllowsNoTiling() async throws {
        let screens = [CGRect(x: 0, y: 0, width: 1440, height: 900),
                       CGRect(x: -1600, y: -150, width: 1600, height: 900)]
        var values = try attributes(screens[1])
        values[3] = NSNumber(value: true)
        let frame = try WindowAccess.decode(values, for: .displaySelection)
        XCTAssertEqual(WindowTile.containing(frame, in: screens), 1)
        XCTAssertThrowsError(try WindowAccess.decode(values))
    }

    @MainActor func testFocusedDialogSelectsLargestOverlapButRejectsMinimized() async throws {
        let screens = [CGRect(x: 0, y: 0, width: 1440, height: 900),
                       CGRect(x: 1440, y: 0, width: 1440, height: 900)]
        var values = try attributes(CGRect(x: 1240, y: 90, width: 800, height: 500))
        values[1] = kAXDialogSubrole as NSString
        let frame = try WindowAccess.decode(values, for: .displaySelection)
        XCTAssertEqual(WindowTile.containing(frame, in: screens), 1)
        XCTAssertThrowsError(try WindowAccess.decode(values))
        values[2] = NSNumber(value: true)
        XCTAssertThrowsError(try WindowAccess.decode(values, for: .displaySelection))
        XCTAssertNil(WindowAccess.focusedFrame(pid: 0))
    }

    @MainActor func testNoWritesForInvalidTargetOrRounding() async throws {
        let window = SimulatedWindow()
        for invalid in [CGRect.null, .zero, .infinite, CGRect(x: 0, y: 0, width: 0.1, height: 1),
                        CGRect(x: 0, y: 0, width: -10, height: 20),
                        CGRect(x: CGFloat.nan, y: 0, width: 20, height: 20)] {
            XCTAssertThrowsError(try window.apply(invalid))
        }
        let rounded = window.original.offsetBy(dx: 0.5, dy: -0.5)
        XCTAssertEqual(try window.apply(rounded), window.original)
        XCTAssertTrue(window.writes.isEmpty)
    }

    @MainActor func testPreflightRefusalDoesNotResize() async throws {
        let window = SimulatedWindow()
        window.validate = { if case .position = $0 { throw CocoaError(.fileWriteNoPermission) } }
        XCTAssertThrowsError(try window.apply(window.target))
        XCTAssertTrue(window.writes.isEmpty)
        XCTAssertEqual(window.rect, window.original)
    }

    @MainActor func testCanMoveWithoutResizingFixedWindow() async throws {
        let window = SimulatedWindow()
        window.validate = { if case .size = $0 { throw CocoaError(.fileWriteNoPermission) } }
        let target = CGRect(origin: window.target.origin, size: window.original.size)
        XCTAssertEqual(try window.apply(target), target)
        XCTAssertEqual(window.writes, [.position(target.origin)])
    }

    @MainActor func testCrossScreenReappliesOnlyConstrainedSize() async throws {
        let window = SimulatedWindow()
        window.intercept = { [unowned window] change in
            if case .size = change, window.rect.minX > 0 { return .size(window.original.size) }
            return change
        }
        let target = window.target
        XCTAssertEqual(try window.apply(target), target)
        XCTAssertEqual(window.writes, [.size(target.size), .position(target.origin), .size(target.size)])
    }

    @MainActor func testMinimumWidthRejectsOverlapAndRestores() async throws {
        let window = SimulatedWindow()
        window.intercept = { change in
            guard case .size(var size) = change else { return change }
            size.width = max(600, size.width)
            return .size(size)
        }
        let target = CGRect(x: -300, y: 20, width: 300, height: 700)
        XCTAssertThrowsError(try window.apply(target))
        XCTAssertEqual(window.rect, window.original)
    }

    @MainActor func testInterruptedPositionWriteUndoesOnlyChangedSize() async throws {
        let window = SimulatedWindow()
        window.intercept = { change in
            if case .position = change { throw CocoaError(.fileWriteNoPermission) }
            return change
        }
        XCTAssertThrowsError(try window.apply(window.target))
        XCTAssertEqual(window.writes, [.size(window.target.size), .position(window.target.origin),
                                        .size(window.original.size)])
        XCTAssertEqual(window.rect, window.original)
    }

    @MainActor func testFailedRollbackReportsUnconfirmedFrame() async throws {
        let window = SimulatedWindow()
        window.intercept = { [unowned window] change in
            guard window.writes.count == 1 else { throw CocoaError(.fileWriteNoPermission) }
            return change
        }
        XCTAssertThrowsError(try window.apply(window.target)) { error in
            XCTAssertTrue(error.localizedDescription.contains("无法确认"))
        }
        XCTAssertNotEqual(window.rect, window.original)
    }
}
