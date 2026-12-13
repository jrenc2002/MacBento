/**
 * [INPUT]: 模拟桌面、不同缩放单位、按下与松开事件。每个预览使用独立通知中心。
 * [OUTPUT]: 验证连续选档方向、候选过期、松键合并、移屏、取消和重复按下。
 * [POS]: 用记录闭包替代 ModeTrial。无须键盘权限，不调用系统模式修改。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import XCTest
@testable import MacBento

final class ScaleKeyPreviewTests: XCTestCase {
    private func mode(_ i: Int) -> DisplayMode {
        let w = 1280 + i * 64, h = w * 9 / 16
        return DisplayMode(width: w, height: h, pixelWidth: w * 2, pixelHeight: h * 2, milliHz: 60_000)
    }

    private func screen(_ id: UInt32 = 1, _ uuid: String = "fixture", current: Int = 6, count: Int = 14) -> DisplayInfo {
        DisplayInfo(id: id, uuid: uuid, name: "示例", builtIn: false, primary: id == 1, current: mode(current),
                    modes: (0..<count).map(mode))
    }

    func testDirectionFollowsSliderAndBoundaryKeepsFinalStep() throws {
        for unit in ScaleUnit.allCases {
            var pick = try XCTUnwrap(ScalePick(screen(), unit: unit))
            XCTAssertTrue(pick.move(.scaleForward))
            XCTAssertEqual(pick.mode, mode(unit == .magnification ? 5 : 7))
            XCTAssertTrue(pick.move(.scaleBackward))
            XCTAssertFalse(pick.changed)
            XCTAssertFalse(pick.move(.moreSpace))
        }
        var pick = try XCTUnwrap(ScalePick(screen(current: 9, count: 10), unit: .magnification))
        XCTAssertFalse(pick.move(.scaleForward))
        XCTAssertEqual(pick.mode, mode(9))
        XCTAssertTrue(pick.move(.scaleBackward))
        XCTAssertEqual(pick.mode, mode(8))
    }

    func testCommitRequiresOriginalModeIdentityUnitAndAvailableSteps() throws {
        var pick = try XCTUnwrap(ScalePick(screen(), unit: .desktop))
        XCTAssertNil(pick.target(in: [screen()], unit: .desktop))
        XCTAssertTrue(pick.move(.scaleForward))
        XCTAssertEqual(pick.target(in: [screen(2, "other"), screen()], unit: .desktop)?.id, 1)
        XCTAssertNil(pick.target(in: [screen(), screen(2)], unit: .desktop))
        XCTAssertNil(pick.target(in: [screen(2)], unit: .desktop))
        XCTAssertNil(pick.target(in: [screen(1, "other")], unit: .desktop))
        XCTAssertNil(pick.target(in: [screen(current: 5)], unit: .desktop))
        XCTAssertNil(pick.target(in: [screen(count: 7)], unit: .desktop))
        XCTAssertNil(pick.target(in: [screen()], unit: .dimensions))
    }

    @MainActor func testReleaseAppliesOnlyMostRecentStepOnce() async throws {
        let preview = ScaleKeyPreview(events: NotificationCenter())
        var steps = [DisplayMode]()
        var applied = [DisplayMode]()
        let released = expectation(description: "交付最后一次选择")
        for _ in 0..<2 {
            preview.press(.scaleForward, screen: screen(), unit: .desktop) { steps.append($0.mode) }
            preview.press(.scaleForward, screen: screen(), unit: .desktop) { _ in XCTFail("忽略重复按下") }
            preview.release(.scaleBackward, delay: .zero) { _ in XCTFail("不能用反向松键提交") }
            preview.release(.scaleForward, delay: .milliseconds(10)) {
                applied.append($0.mode)
                released.fulfill()
            }
        }
        XCTAssertEqual(steps, [mode(7), mode(8)])
        XCTAssertTrue(applied.isEmpty)
        await fulfillment(of: [released], timeout: 5)
        XCTAssertEqual(applied, [mode(8)])
        XCTAssertNil(preview.pick)
    }

    @MainActor func testNewPressOnOtherScreenStartsFromThatScreen() async throws {
        let preview = ScaleKeyPreview(events: NotificationCenter())
        preview.press(.scaleForward, screen: screen(), unit: .desktop) { _ in }
        preview.release(.scaleForward, delay: .zero) { _ in XCTFail("旧屏幕的计时必须取消") }
        preview.press(.scaleForward, screen: screen(2, "other", current: 3), unit: .desktop) { _ in }
        var selected: ScalePick?
        let released = expectation(description: "切换到第二块屏幕")
        preview.release(.scaleForward, delay: .zero) {
            selected = $0
            released.fulfill()
        }
        await fulfillment(of: [released], timeout: 5)
        XCTAssertEqual(selected?.display.id, 2)
        XCTAssertEqual(selected?.mode, mode(4))
    }

    @MainActor func testReturningToOriginOrCancellingClearsPendingPreview() async throws {
        let preview = ScaleKeyPreview(events: NotificationCenter())
        for action in [ShortcutAction.scaleForward, .scaleBackward, .scaleForward] {
            preview.press(action, screen: screen(), unit: .dimensions) { _ in }
            preview.release(action, delay: .milliseconds(5)) { _ in XCTFail("不应执行试用") }
            if action == .scaleBackward { XCTAssertNil(preview.pick) }
        }
        preview.cancel()
        try await Task.sleep(for: .milliseconds(45))
        XCTAssertNil(preview.pick)
    }

    @MainActor func testNotificationsCancelWaitingSelectionWithoutAnyScreenWrite() async throws {
        for event in [NSApplication.didChangeScreenParametersNotification, NSWorkspace.willSleepNotification,
                      NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification,
                      NSWorkspace.activeSpaceDidChangeNotification] {
            let center = NotificationCenter()
            let preview = ScaleKeyPreview(events: center)
            preview.press(.scaleForward, screen: screen(), unit: .desktop) { _ in }
            preview.release(.scaleForward, delay: .seconds(1)) { _ in XCTFail("事件发生后不能切换") }
            center.post(name: event, object: nil)
            try await Task.sleep(for: .milliseconds(50))
            XCTAssertNil(preview.pick, event.rawValue)
        }
    }

    @MainActor func testHoldingAtBoundaryDoesNotApplyBeforeRelease() async throws {
        let preview = ScaleKeyPreview(events: NotificationCenter())
        var seen = [DisplayMode]()
        let boundary = expectation(description: "长按到达最后一档")
        boundary.expectedFulfillmentCount = 2
        preview.press(.scaleForward, screen: screen(current: 11), unit: .dimensions) {
            seen.append($0.mode)
            boundary.fulfill()
        }
        await fulfillment(of: [boundary], timeout: 5)
        // 到达边界后，再经过一次常规步进间隔也不能重复提示或提交。
        try await Task.sleep(for: .milliseconds(180))
        XCTAssertEqual(seen, [mode(12), mode(13)])
        XCTAssertEqual(preview.pick?.mode, mode(13))
        preview.cancel()
        preview.release(.scaleForward, delay: .zero) { _ in XCTFail("已取消的松键不能执行") }
        XCTAssertNil(preview.pick)
    }
}
