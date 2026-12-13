/**
 * [INPUT]: 合成宽高、比例倍数以及按旧格式保存的百分比草稿。
 * [OUTPUT]: 核对按最简比例细分的档位、端点、上限、旋转和保存后重读。
 * [POS]: 虚拟屏生成器的离线测试。不会注册桌面或写用户偏好。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class VirtualSpacingTests: XCTestCase {
    private func profile(start: UInt32, end: UInt32, step: UInt32) throws -> VirtualProfile {
        let data = Data("""
        {"start":\(start),"end":\(end),"step":\(step),"unit":"multiple"}
        """.utf8)
        var profile = VirtualProfile(id: 1, name: "测试")
        profile.scaleRange = try JSONDecoder().decode(VirtualScaleRange.self, from: data)
        return profile
    }

    func testRatioStepUsesEveryExactMultipleWithinBounds() throws {
        let value = try profile(start: 98, end: 102, step: 1)
        XCTAssertNil(value.problem)
        XCTAssertEqual(value.automaticModes.map(\.width), [1952,1936,1904,1888])
        XCTAssertEqual(value.automaticModes.map(\.height), [1098,1089,1071,1062])
        let data = try JSONEncoder().encode(value)
        var draft = VirtualDraft(try JSONDecoder().decode(VirtualProfile.self, from: data))
        draft.rotate()
        XCTAssertEqual(draft.preview.modes.map(\.height), value.modes.map(\.width))
    }

    func testMultiplesStayAlignedAcrossBoundChangesAndSkipManualSizes() throws {
        var value = try profile(start: 91, end: 110, step: 3)
        value.customModes = [.init(width: 2016, height: 1134, refreshRate: 60)]
        XCTAssertEqual(value.automaticModes.map(\.width), [2112,2064,1968,1872,1824,1776])
        value.scaleRange?.start = 92
        XCTAssertEqual(value.automaticModes.map(\.width), [2112,2064,1968,1872,1824,1776])
        value.scaleRange?.step = 0
        XCTAssertNotNil(value.problem)
        XCTAssertTrue(value.automaticModes.isEmpty)
    }

    func testBoundChecksUseExactStepCountBeforeAllocating() throws {
        var v = try profile(start: 50, end: 150, step: 1)
        v.width = 3840
        v.height = 2160
        XCTAssertNotNil(v.problem)
        XCTAssertTrue(v.automaticModes.isEmpty)
        v.scaleRange?.step = 4
        XCTAssertNil(v.problem)
        XCTAssertEqual(v.modes.count, 61)
        v.scaleRange?.end = .max
        XCTAssertNotNil(v.problem)
        XCTAssertTrue(v.automaticModes.isEmpty)
        v.scaleRange?.end = 50
        v.scaleRange?.step = 11
        XCTAssertNotNil(v.problem)
    }

    func testDocumentedRangeAndDraftStepIndependence() throws {
        let v = try profile(start: 80, end: 120, step: 1)
        XCTAssertEqual(v.modes.count, 49)
        XCTAssertEqual(v.automaticModes.first?.width, 2304)
        XCTAssertEqual(v.automaticModes.last?.width, 1536)
        var draft = VirtualDraft(v)
        draft.spacing = .percent
        draft.step = "5"
        XCTAssertEqual(draft.preview.modes.count, 9)
        draft.spacing = .multiple
        XCTAssertEqual(draft.preview, v)
        draft.rotate()
        XCTAssertEqual(draft.preview.modes.map(\.height), v.modes.map(\.width))
    }

    func testHugeInputAndIrreducibleSizesDoNotInventSteps() throws {
        var v = try profile(start: 90, end: 110, step: 1)
        v.width = 1919
        v.height = 1080
        XCTAssertEqual(v.modes, [v.primary])
        let extreme = try profile(start: .max, end: .max, step: .max)
        let huge = VirtualMode(width: .max, height: .max, refreshRate: 60)
        XCTAssertTrue(huge.scaled(in: extreme.scaleRange).isEmpty)
    }

    func testOldPercentagesRetainOriginalRounding() throws {
        var old = VirtualProfile(id: 2, name: "旧")
        old.scaleRange = try JSONDecoder().decode(VirtualScaleRange.self, from: Data(
            #"{"start":98,"end":102,"step":1}"#.utf8
        ))
        XCTAssertEqual(old.automaticModes.map(\.width), [1952,1936,1904,1888])
        old.scaleRange?.step = 3
        XCTAssertEqual(VirtualDraft(old).preview.automaticModes.map(\.width), [1936,1888])
        XCTAssertEqual(VirtualDraft(old).preview, old)
    }
}
