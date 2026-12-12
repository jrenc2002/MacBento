/**
 * [INPUT]: 使用合成窗口标识、模拟输出和仅存在于内存的音效会话。
 * [OUTPUT]: 验证重复显示、重叠窗口、多个输出、睡眠恢复和启动中断时的监听需求。
 * [POS]: 独立检查 AudioController 的订阅边界，不创建系统音频设备或申请授权。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AudioDSP
import XCTest
@testable import MacBento

@MainActor private final class DemandPlayback: AudioProcessing {
    func update(_ parameters: MBParameters) {}
    func meters() -> MBMeters { MBMeters() }
    func clearClip() {}
    func stop() {}
}

final class AudioDemandTests: XCTestCase {
    func testMenuAndMultipleWindowsOwnSeparateInterests() {
        var demand = AudioDemand()
        let panel = AudioDemand.Source.window(UUID())
        let mixer = AudioDemand.Source.window(UUID())
        XCTAssertFalse(demand.active)
        XCTAssertEqual(demand.set(false, for: .menu), .none)
        XCTAssertEqual(demand.set(true, for: .menu), .start)
        XCTAssertEqual(demand.set(true, for: .menu), .none)
        XCTAssertEqual(demand.set(true, for: panel), .refresh)
        XCTAssertEqual(demand.set(true, for: mixer), .refresh)
        XCTAssertEqual(demand.set(false, for: panel), .none)
        XCTAssertEqual(demand.set(false, for: .menu), .none)
        XCTAssertEqual(demand.set(false, for: .menu), .none)
        XCTAssertTrue(demand.active)
        XCTAssertEqual(demand.set(false, for: mixer), .stop)
        XCTAssertFalse(demand.active)
        XCTAssertEqual(demand.set(true, for: .menu), .start)
    }

    @MainActor func testEveryPlaybackCountsAcrossSleepUntilLastFailure() async {
        var demand = AudioDemand()
        var failures = [@MainActor (String) -> Void]()
        @MainActor func make(_ id: UInt32) -> SoftwareAudioRack {
            let rack = SoftwareAudioRack(device: id, uid: UUID().uuidString, name: "模拟输出") {
                _, _, _, failure in
                failures.append(failure)
                return DemandPlayback()
            }
            let source = AudioDemand.Source.session(ObjectIdentifier(rack))
            rack.onActivityChanged = { active in _ = demand.set(active, for: source) }
            return rack
        }
        let first = make(1), other = make(2)
        XCTAssertEqual(demand.set(true, for: .menu), .start)
        first.start()
        other.start()
        XCTAssertEqual(demand.set(false, for: .menu), .none)
        first.stop()
        other.suspend()
        XCTAssertTrue(demand.active)
        other.resume()
        guard failures.count == 3 else { return XCTFail("两个输出启动并恢复一次应产生三份独立回调。") }
        failures[1]("旧会话")
        XCTAssertTrue(demand.active)
        failures[2]("当前会话")
        XCTAssertFalse(demand.active)
        XCTAssertTrue(other.requested)
        XCTAssertEqual(other.failure, "当前会话")
        other.stop()
        XCTAssertFalse(demand.active)
    }

    @MainActor func testInterruptedStartReleasesInterestButKeepsUserSelection() async {
        var transitions = [Bool]()
        let rack = SoftwareAudioRack(device: 7, uid: UUID().uuidString, name: "模拟输出") {
            _, _, _, failure in
            failure("启动中断")
            return DemandPlayback()
        }
        rack.onActivityChanged = { transitions.append($0) }
        rack.start()
        XCTAssertTrue(rack.requested)
        XCTAssertFalse(rack.running)
        rack.stop()
        XCTAssertEqual(transitions, [true, false])
    }

    @MainActor func testDeviceLossBeforeStartDoesNotCreatePlayback() async {
        let rack = SoftwareAudioRack(device: 8, uid: UUID().uuidString, name: "模拟输出") {
            _, _, _, _ in
            XCTFail("已断开的输出仍在申请播放。")
            return DemandPlayback()
        }
        rack.onActivityChanged = { [weak rack] active in
            if active { rack?.stop() }
        }
        rack.start()
        XCTAssertEqual(rack.state, .stopped)
    }
}
