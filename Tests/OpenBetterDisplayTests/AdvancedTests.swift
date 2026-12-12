/**
 * [INPUT]: 使用 AdvancedDisplayAPI 的设备分类和 DisplayPreview 的单调时钟判断。
 * [OUTPUT]: 验证断开保护、读回、确认期限与自动恢复，不调用显示器写接口。
 * [POS]: Advanced 的离线测试，覆盖屏幕被移出系统在线列表后的确认逻辑。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import OpenBetterDisplay

final class AdvancedTests: XCTestCase {
    private let start = ContinuousClock.now
    private let target = DisplayEndpoint(id: 5, uuid: "fixture", name: "测试显示器")

    func testVirtualScreensAndUnknownDevicesCannotServeAsFallback() {
        let edid = Data(repeating: 0, count: 128)
        XCTAssertFalse(AdvancedDisplayAPI.isPhysicalDisplay([:]))
        XCTAssertFalse(AdvancedDisplayAPI.isPhysicalDisplay(["IODisplayEDID": Data()]))
        for key in ["kCGDisplayIsVirtualDevice", "kCGDisplayIsAirPlay", "kCGDisplayIsSidecar"] {
            XCTAssertFalse(AdvancedDisplayAPI.isPhysicalDisplay([key: true, "IODisplayEDID": edid]))
        }
        XCTAssertTrue(AdvancedDisplayAPI.isPhysicalDisplay(["IODisplayEDID": edid]))
        XCTAssertTrue(AdvancedDisplayAPI.isPhysicalDisplay(["IODisplayLocation": "IOService:/test"]))
    }

    func testLosingTheRemainingScreenImmediatelyCancelsDisconnect() {
        let preview = DisplayPreview(target: target, original: .connected(true), requested: .connected(false), start: start)
        XCTAssertEqual(preview.decision(now: start, observed: .connected(false), hasOtherScreen: true), .allowConfirmation)
        XCTAssertEqual(preview.decision(now: start, observed: .connected(false), hasOtherScreen: false), .restore)
        XCTAssertEqual(preview.decision(now: start, observed: nil, hasOtherScreen: false), .restore)
    }

    func testOnlyReadBackChangesCanBeKept() {
        let preview = DisplayPreview(target: target, original: .hdr(false), requested: .hdr(true), start: start)
        XCTAssertEqual(preview.decision(now: start, observed: .hdr(false), hasOtherScreen: false), .wait)
        XCTAssertEqual(preview.decision(now: start, observed: nil, hasOtherScreen: false), .wait)
        XCTAssertEqual(preview.decision(now: start + .seconds(5), observed: nil, hasOtherScreen: true), .restore)
        XCTAssertEqual(preview.decision(now: start + .seconds(5), observed: .hdr(true), hasOtherScreen: false), .allowConfirmation)
    }

    func testDeadlineTakesPriorityOverLateConfirmation() {
        let preview = DisplayPreview(target: target, original: .rotation(0), requested: .rotation(90), start: start)
        let deadline = start + .seconds(DisplayPreview.timeout)
        XCTAssertEqual(preview.decision(now: deadline, observed: .rotation(90), hasOtherScreen: true), .restore)
        XCTAssertEqual(preview.decision(now: deadline - .milliseconds(1), observed: .rotation(90),
                                        hasOtherScreen: false), .allowConfirmation)
    }
}
