/**
 * [INPUT]: 合成桌面、旧组 JSON、内存亮度和不同量程的硬件读数。
 * [OUTPUT]: 验证同步变化量的名单、限幅、重叠、身份核对、读回和失败隔离。
 * [POS]: Groups 与硬件队列的离线回归。全部读写均由测试注入。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class GroupDeltaTests: XCTestCase {
    private func screen(_ id: UInt32, _ uuid: String) -> DisplayInfo {
        let mode = DisplayMode(width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, milliHz: 60000)
        return DisplayInfo(id: id, uuid: uuid, name: uuid, builtIn: false, primary: id == 1,
                           current: mode, modes: [mode])
    }

    private var displays: GroupDisplays { GroupDisplays([screen(2, "b"), screen(1, "a"), screen(3, "c")]) }

    private func group(_ control: DisplayGroup.Control = .dimming) -> DisplayGroup {
        var item = DisplayGroup(name: "测试", members: ["a": "A", "b": "B", "c": "C"])
        item.controls = [control]
        item[delta: control] = true
        return item
    }

    func testDeltaIsIndependentOfMembershipListsAndDefaultsToOff() throws {
        let old = """
        {"id":"11111111-2222-3333-4444-555555555555","name":"旧组","members":{"a":"A","b":"B"},
         "enabled":true,"requireAll":false,"controls":["dimming","backlight"],"routes":{
         "backlight":{"sources":["a"],"receivers":["b"],"primaryOnly":true}}}
        """
        let original = try JSONDecoder().decode(DisplayGroup.self, from: Data(old.utf8))
        var item = original
        for control in DisplayGroup.Control.allCases {
            XCTAssertFalse(item[delta: control])
            item[delta: control] = true
            XCTAssertEqual(item[delta: control], control != .tone)
        }
        let copy = try JSONDecoder().decode(DisplayGroup.self, from: JSONEncoder().encode(item))
        XCTAssertEqual(item, copy)
        for control in DisplayGroup.Control.allCases { item[delta: control] = false }
        XCTAssertEqual(item, original)
    }

    func testDimmingAddsOnlyActualChangeAndStopsAtBoundaries() throws {
        let plan = try XCTUnwrap(displays.plan(for: 1, control: .dimming, groups: [group()]))
        var values = ["a": 0.3, "b": 0.8, "c": 0.1]
        var written = [String]()
        func adjust(_ value: Double) {
            plan.dim(value, read: { values[$0.uuid] }) { display, next in
                written.append(display.uuid)
                values[display.uuid] = next
            }
        }
        adjust(0.7)
        XCTAssertEqual(written, ["a", "b", "c"])
        XCTAssertEqual(values["b"], 1)
        XCTAssertEqual(try XCTUnwrap(values["c"]), 0.5, accuracy: 1e-8)
        adjust(0.1)
        XCTAssertEqual(try XCTUnwrap(values["b"]), 0.4, accuracy: 1e-8)
        XCTAssertEqual(values["c"], 0)
        written = []
        adjust(0.1)
        XCTAssertTrue(written.isEmpty)
        values.removeValue(forKey: "c")
        adjust(0.2)
        XCTAssertEqual(written, ["a", "b"])
    }

    func testSourceFailureCannotMoveRelativeReceivers() throws {
        let plan = try XCTUnwrap(displays.plan(for: 1, control: .dimming, groups: [group()]))
        var written = [String]()
        plan.dim(0.8, read: { _ in 0.3 }) { display, _ in written.append(display.uuid) }
        XCTAssertEqual(written, ["a"])
        plan.dim(0.8, read: { _ in nil }) { _, _ in XCTFail("缺失原始值") }
    }

    func testOverlappingGroupsApplyAbsoluteOnceAndIgnoreIndirectOrAmbiguousTargets() throws {
        var relative = group()
        relative[route: .dimming] = .init(sources: ["a"], receivers: ["b", "c"], primaryOnly: true)
        let absolute = DisplayGroup(name: "AB", members: ["a":"A", "b":"B"])
        let indirect = DisplayGroup(name: "BC", members: ["b":"B", "c":"C"])
        for groups in [[relative, absolute, indirect], [indirect, absolute, relative]] {
            let plan = try XCTUnwrap(displays.plan(for: 1, control: .dimming, groups: groups))
            var values = ["a": 0.1, "b": 0.7, "c": 0.2]
            var written = [String]()
            plan.dim(0.4, read: { values[$0.uuid] }) { display, next in
                values[display.uuid] = next
                written.append(display.uuid)
            }
            XCTAssertEqual(written, ["a", "b", "c"])
            XCTAssertEqual(values["b"], 0.4)
            XCTAssertEqual(try XCTUnwrap(values["c"]), 0.5, accuracy: 1e-8)
        }
        let duplicate = GroupDisplays([screen(2, "b"), screen(1, "a"), screen(3, "b")])
        XCTAssertEqual(duplicate.members(for: 1, control: .dimming, groups: [relative]).map(\.uuid), ["a"])
    }

    func testDDCUsesSourceAndReceiverStepsAndClamps() throws {
        var source = DDCReading(current: 2, maximum: 10)
        let delta = try LevelAdjustment.measure(0.36).apply(current: { true }, read: { source }, write: {
            source = DDCReading(current: $0, maximum: 10)
        })
        XCTAssertEqual(source.current, 4)
        XCTAssertEqual(delta, 0.2, accuracy: 1e-8)
        var receiver = DDCReading(current: 85, maximum: 100)
        let received = try LevelAdjustment.offset(delta).apply(current: { true }, read: { receiver }, write: {
            receiver = DDCReading(current: $0, maximum: 100)
        })
        XCTAssertEqual(receiver.current, 100)
        XCTAssertEqual(received, 0.15, accuracy: 1e-8)
        _ = try LevelAdjustment.offset(delta).apply(current: { true }, read: { receiver }, write: { _ in
            XCTFail("已达上限")
        })
    }

    func testIdentityRangeAndReadbackFailClosed() throws {
        let action = LevelAdjustment.measure(0.4)
        var valid = true
        XCTAssertThrowsError(try action.apply(current: { valid }, read: {
            valid = false
            return DDCReading(current: 10, maximum: 100)
        }, write: { _ in XCTFail("设备身份变化") }))
        for reading in [DDCReading(current: 0, maximum: 0), DDCReading(current: 2, maximum: 1)] {
            XCTAssertThrowsError(try action.apply(current: { true }, read: { reading },
                                                  write: { _ in XCTFail("无效原始值") }))
        }
        for after in [DDCReading(current: 40, maximum: 80), DDCReading(current: 39, maximum: 100)] {
            var reading = DDCReading(current: 10, maximum: 100)
            XCTAssertThrowsError(try action.apply(current: { true }, read: { reading }, write: { _ in
                reading = after
            }))
        }
        XCTAssertThrowsError(try LevelAdjustment.offset(.nan).target(from: 0.4))
        XCTAssertThrowsError(try LevelAdjustment.measure(2).target(from: 0.4))
        XCTAssertThrowsError(try LevelAdjustment.offset(0.3).target(from: .infinity))
    }

    func testAppleUsesVerifiedFractionAndSkipsMissingOrIncorrectReadback() throws {
        let change = LevelAdjustment.measure(0.65)
        let actual = try change.applyApple(0.5, current: { true }, read: { 0.653 }, write: {
            XCTAssertEqual($0, 0.65)
        })
        XCTAssertEqual(actual, 0.153, accuracy: 1e-8)
        XCTAssertThrowsError(try change.applyApple(0.5, current: { true }, read: { nil }, write: { _ in }))
        XCTAssertThrowsError(try change.applyApple(0.5, current: { true }, read: { 0.60 }, write: { _ in }))
        XCTAssertThrowsError(try change.applyApple(0.5, current: { false }, read: { 0.65 }, write: { _ in
            XCTFail("写入前已换屏")
        }))
    }

    func testAbsoluteLevelKeepsOriginalReadBudget() throws {
        var reads = 0
        let request = LevelAdjustment.absolute(0.4)
        _ = try request.apply(current: { true }, read: {
            reads += 1
            return DDCReading(current: 0, maximum: 200)
        }, write: { XCTAssertEqual($0, 80) })
        XCTAssertEqual(reads, 1)
        _ = try request.applyApple(0.5, current: { true }, read: {
            XCTFail("同值同步不需要额外读回")
            return nil
        }, write: { XCTAssertEqual($0, 0.4) })
        var item = group()
        item[delta: .dimming] = false
        let plan = try XCTUnwrap(displays.plan(for: 1, control: .dimming, groups: [item]))
        var values = [Double]()
        plan.dim(0.7, read: { _ in XCTFail("同值同步不读取旧值"); return nil }) { _, next in
            values.append(next)
        }
        XCTAssertEqual(values, [0.7, 0.7, 0.7])
    }

    @MainActor func testHardwareFailureIsolationAndOptOut() async throws {
        let plan = try XCTUnwrap(displays.plan(for: 1, control: .backlight, groups: [group(.backlight)]))
        var writes = [String]()
        do {
            try await plan.hardware(0.55) { display, action in
                writes.append(display.uuid)
                if display.uuid == "a" {
                    XCTAssertEqual(action, .measure(0.55))
                    return -0.25
                }
                XCTAssertEqual(action, .offset(-0.25))
                if display.uuid == "b" { throw HardwareError.noReply }
                return 0
            }
            XCTFail("应报告接收屏读取错误")
        } catch { XCTAssertTrue(error.localizedDescription.contains("b")) }
        XCTAssertEqual(writes, ["a", "b", "c"])
        writes = []
        do {
            try await plan.hardware(0.55) { display, _ in
                writes.append(display.uuid)
                throw HardwareError.noDevice
            }
            XCTFail("应报告来源失效")
        } catch { XCTAssertEqual(error as? HardwareError, .noDevice) }
        XCTAssertEqual(writes, ["a"])

        let single = try XCTUnwrap(displays.plan(for: 1, control: .backlight, groups: []))
        try await single.hardware(0.55) { display, action in
            XCTAssertEqual(display.uuid, "a")
            XCTAssertEqual(action, .absolute(0.55))
            return 0
        }
    }
}
