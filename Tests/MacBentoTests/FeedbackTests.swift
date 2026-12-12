/**
 * [INPUT]: 合成的多屏桌面、可见区域、调节目标和归一化读数。
 * [OUTPUT]: 验证提示选屏与失效回退、三种定位、极小桌面适配及 16 段量化。
 * [POS]: Shortcuts 纯计算回归。不打开浮窗，不查询真实设备，不访问用户偏好。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics
import XCTest
@testable import MacBento

final class FeedbackTests: XCTestCase {
    private let screens: [(id: CGDirectDisplayID?, frame: CGRect)] = [
        (42, CGRect(x: 0, y: 0, width: 1920, height: 1080)),
        (7, CGRect(x: -1280, y: 0, width: 1280, height: 720)),
        (9, CGRect(x: 0, y: 1080, width: 1440, height: 900))
    ]

    func testMainPointerAndAdjustedScreensCanDiffer() {
        let pointer = CGPoint(x: -240, y: 310)
        XCTAssertEqual(FeedbackTarget.main.index(in: screens, pointer: pointer, displayID: 9), 0)
        XCTAssertEqual(FeedbackTarget.pointer.index(in: screens, pointer: pointer, displayID: 9), 1)
        XCTAssertEqual(FeedbackTarget.adjusted.index(in: screens, pointer: pointer, displayID: 9), 2)
    }

    func testMissingTargetFallsBackToPointerThenPrimary() {
        let pointer = CGPoint(x: 300, y: 1100)
        XCTAssertEqual(FeedbackTarget.adjusted.index(in: screens, pointer: pointer, displayID: nil), 2)
        XCTAssertEqual(FeedbackTarget.adjusted.index(in: screens, pointer: pointer, displayID: 404), 2)
        let gap = CGPoint(x: -400, y: 900)
        XCTAssertEqual(FeedbackTarget.adjusted.index(in: screens, pointer: gap, displayID: 404), 0)
        XCTAssertEqual(FeedbackTarget.pointer.index(in: screens, pointer: gap, displayID: 9), 0)
        for target in FeedbackTarget.allCases {
            XCTAssertNil(target.index(in: [], pointer: pointer, displayID: 9))
        }
    }

    func testPlacementUsesVisibleDesktopInAppKitCoordinates() throws {
        let bounds = CGRect(x: -1520, y: -300, width: 1440, height: 800)
        let top = try XCTUnwrap(FeedbackPlacement.top.frame(in: bounds))
        let corner = try XCTUnwrap(FeedbackPlacement.topRight.frame(in: bounds))
        let bottom = try XCTUnwrap(FeedbackPlacement.bottom.frame(in: bounds))
        XCTAssertEqual(top.midX, bounds.midX)
        XCTAssertEqual(bottom.midX, bounds.midX)
        XCTAssertEqual(top.maxY, bounds.maxY - 20)
        XCTAssertEqual(corner.maxY, top.maxY)
        XCTAssertEqual(corner.maxX, bounds.maxX - 20)
        XCTAssertEqual(bottom.minY, bounds.minY + bounds.height * 0.12, accuracy: 1e-10)
        XCTAssertEqual(bottom.size, FeedbackPlacement.size)
    }

    func testSmallVisibleFramesContainTheWholePanel() throws {
        for placement in FeedbackPlacement.allCases {
            XCTAssertNil(placement.frame(in: .zero))
            XCTAssertNil(placement.frame(in: .infinite))
            for bounds in [CGRect(x: -250, y: 130, width: 130, height: 500),
                           CGRect(x: 20, y: -90, width: 800, height: 39),
                           CGRect(x: -80, y: -100, width: 262, height: 80)] {
                let frame = try XCTUnwrap(placement.frame(in: bounds))
                XCTAssertTrue(bounds.contains(frame))
                XCTAssertEqual(frame.width / frame.height, 260 / 78.0, accuracy: 1e-10)
            }
        }
    }

    func testSegmentsDoNotRoundThePercentageOrContinuousReading() throws {
        XCTAssertEqual(FeedbackReading.segments, 16)
        for step in 0...16 {
            XCTAssertEqual(FeedbackReading(Double(step) / 16)?.filled, step)
        }
        let value = try XCTUnwrap(FeedbackReading(0.61))
        XCTAssertEqual(value.filled, 10)
        XCTAssertEqual(value.value, 0.61)
        XCTAssertEqual(FeedbackReading(-0.2)?.filled, 0)
        XCTAssertEqual(FeedbackReading(1.2)?.filled, 16)
    }

    func testMissingOrInvalidReadingLeavesOnlyTheTitleAndIcon() {
        XCTAssertNil(FeedbackReading(nil))
        for value in [Double.nan, .infinity, -.infinity] {
            XCTAssertNil(FeedbackReading(value))
        }
    }
}
