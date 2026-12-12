/**
 * [INPUT]: 使用内建屏状态、AdvancedDisplayAPI 设备分类、信号字典和 DisplayPreview 的单调时钟。
 * [OUTPUT]: 验证设备类别、信号格式、断开保护、读回、确认期限与自动恢复，不调用显示器写接口。
 * [POS]: Advanced 的离线测试，覆盖屏幕被移出系统在线列表后的确认逻辑。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import OpenBetterDisplay

final class AdvancedTests: XCTestCase {
    private let start = ContinuousClock.now
    private let target = DisplayEndpoint(id: 5, uuid: "fixture", name: "测试显示器")

    func testOnlyAnIdentifiedDisconnectedPanelCanReconnect() {
        func panel(builtIn: Int32 = 1, uuid: String? = "panel", online: Int32 = 0,
                   mirrored: Int32 = 0, closed: Bool = false, supported: Bool = true) -> BuiltInRecovery? {
            BuiltInRecovery(id: 1, uuid: uuid, builtIn: builtIn, online: online, mirrored: mirrored,
                            closed: closed, canEnable: supported)
        }
        XCTAssertNil(panel(builtIn: 0, online: 1))
        XCTAssertNil(panel(builtIn: -1))
        XCTAssertNil(panel(uuid: nil))
        XCTAssertNil(panel(online: -1))
        XCTAssertEqual(panel()?.state, .disconnected)
        XCTAssertEqual(panel(closed: true)?.state, .closed)
        XCTAssertEqual(panel(online: 1, mirrored: 1)?.state, .mirrored)
        XCTAssertEqual(panel(online: 1)?.state, .unavailable)
        XCTAssertEqual(panel(mirrored: -1)?.state, .unavailable)
        XCTAssertEqual(panel(supported: false)?.state, .unavailable)
    }

    func testSignalCandidatesMatchTheActiveTiming() throws {
        func row(_ id: Int, virtual: Bool = false) -> [String: Any] {
            ["ID": id, "Depth": 10, "PixelEncoding": 2, "EOTF": 2, "DynamicRange": 1,
             "Colorimetry": 7, "IsVirtual": virtual]
        }
        let timing: [String: Any] = [
            "HorizontalAttributes": ["Active": 3840],
            "VerticalAttributes": ["Active": 2160, "SyncRate": 60 * 65536, "PreciseSyncRate": 3928230],
            "ColorModes": [row(1, virtual: true), row(2), row(3), row(3)],
            "UnsafeColorElementIDs": [2], "DSCRequiredColorElementIDs": [3]
        ]
        let result = try XCTUnwrap(DisplaySignal(active: timing, width: 3840, height: 2160,
                                               transport: ["Upstream": "DP", "Downstream": "HDMI"]))
        XCTAssertEqual(result.transport, "DisplayPort → HDMI")
        XCTAssertEqual(try XCTUnwrap(result.refresh), 59.94, accuracy: 0.001)
        XCTAssertEqual(result.candidates.map(\.id), [3])
        let option = try XCTUnwrap(result.candidates.first)
        XCTAssertEqual(option.transfer, "HDR PQ")
        XCTAssertEqual(option.depth, "10 位")
        XCTAssertEqual(option.encoding, "YCbCr 4:2:2")
        XCTAssertEqual(option.range, "有限范围")
        XCTAssertTrue(option.compressed)
        XCTAssertNil(DisplaySignal(active: timing, width: 1920, height: 1080, transport: nil))
    }

    func testIncompleteFormatsAreIgnoredAndUnknownCodesRemainUnknown() throws {
        XCTAssertNil(SignalFormat(id: 1, row: [:], compressed: false))
        let row = ["Depth": 8, "PixelEncoding": 98, "EOTF": 99, "DynamicRange": 2]
        let unknown = try XCTUnwrap(SignalFormat(id: 1, row: row, compressed: false))
        XCTAssertEqual(unknown.encoding, "编码 98")
        XCTAssertEqual(unknown.transfer, "曲线 99")
        XCTAssertEqual(unknown.range, "范围未知")
    }

    func testVirtualStateDistinguishesMissingEvidenceFromPhysicalDisplays() {
        XCTAssertNil(AdvancedDisplayAPI.virtualState([:]))
        XCTAssertNil(AdvancedDisplayAPI.virtualState(["kCGDisplayIsAirPlay": false]))
        XCTAssertEqual(AdvancedDisplayAPI.virtualState(["kCGDisplayIsVirtualDevice": true]), true)
        XCTAssertEqual(AdvancedDisplayAPI.virtualState(["kCGDisplayIsVirtualDevice": false]), false)
        XCTAssertEqual(AdvancedDisplayAPI.virtualState(["IODisplayLocation": "IOService:/display"]), false)
        for key in ["kCGDisplayIsAirPlay", "kCGDisplayIsSidecar"] {
            XCTAssertEqual(AdvancedDisplayAPI.virtualState([key: true, "kCGDisplayIsVirtualDevice": false]), true)
        }
    }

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
