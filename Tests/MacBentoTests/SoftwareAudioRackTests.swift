/**
 * [INPUT]: 隔离的偏好域、合成输出标识与内存会话。故障和计量由测试主动触发。
 * [OUTPUT]: 验证设备隔离、启动期间故障、恢复、旧通知、手动音量、纯软件衰减与调音旁路。
 * [POS]: 在控制器和 AudioDSP 间复核参数流。不创建系统音频设备或申请授权。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AudioDSP
import XCTest
@testable import MacBento

@MainActor private final class FakePlayback: AudioProcessing {
    var last: MBParameters
    var stops = 0
    var samples = MBMeters()
    let failure: @MainActor (String) -> Void

    init(_ initial: MBParameters, failure: @escaping @MainActor (String) -> Void) {
        last = initial
        self.failure = failure
    }

    func update(_ parameters: MBParameters) { last = parameters }
    func meters() -> MBMeters { samples }
    func clearClip() { samples.clipped = false }
    func stop() { stops += 1 }
}

final class SoftwareAudioRackTests: XCTestCase {
    private let suite = "MacBento.Audio." + UUID().uuidString
    private var defaults: UserDefaults { UserDefaults(suiteName: suite)! }
    private var started = [FakePlayback]()

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    @MainActor private func device(uid: String = "测试设备-A", id: UInt32 = 23) -> SoftwareAudioRack {
        SoftwareAudioRack(device: id, uid: uid, name: "相同名称", defaults: defaults) {
            [weak self] device, identity, parameters, failure in
            XCTAssertEqual(identity, uid)
            XCTAssertEqual(device, id)
            let session = FakePlayback(parameters, failure: failure)
            self?.started.append(session)
            return session
        }
    }

    @MainActor func testPreferenceIsolationAndExplicitStart() async throws {
        let first = device()
        first.profile.level = 0.6
        first.profile.tuning.eqDB[9] = -3
        first.profile.tuning.tenBand = true
        first.profile.tuning.bassDB = 4
        XCTAssertTrue(started.isEmpty)
        first.start()
        first.start()
        XCTAssertEqual(started.count, 1)
        XCTAssertEqual(started[0].last.eqDB.9, -3)
        XCTAssertEqual(started[0].last.volume, 0.36, accuracy: 0.0001)
        first.stop()
        let same = device(id: 28)
        XCTAssertEqual(same.profile, first.profile)
        XCTAssertFalse(same.requested)
        XCTAssertEqual(device(uid: "测试设备-B").profile, AudioProfile())
        same.profile.tuning.resetEQ()
        XCTAssertTrue(same.profile.tuning.tenBand)
        XCTAssertEqual(same.profile.tuning.eqDB, Array(repeating: 0, count: 10))
        XCTAssertEqual(same.profile.tuning.bassDB, 0)
    }

    @MainActor func testWakeAndStaleFailure() async throws {
        let rack = device()
        rack.start()
        let first = try XCTUnwrap(started.first)
        rack.suspend()
        XCTAssertEqual(rack.state, .suspended)
        XCTAssertEqual(first.stops, 1)
        rack.resume()
        XCTAssertEqual(started.count, 2)
        first.failure("旧通知")
        XCTAssertTrue(rack.running)
        started[1].failure("格式已变")
        XCTAssertEqual(rack.failure, "格式已变")
        XCTAssertNil(rack.meters())
        XCTAssertFalse(rack.route(hardwareMute: false).volumeAvailable)
        rack.stop()
        rack.resume()
        XCTAssertEqual(started.count, 2)
    }

    @MainActor func testBypassRetainsSoftwareMuteAndIndependentBanks() async throws {
        let rack = device()
        rack.start()
        let stream = try XCTUnwrap(started.first)
        rack.profile.muted = true
        rack.profile.level = 0.5
        rack.profile.tuning.bypass = true
        XCTAssertTrue(stream.last.bypass && stream.last.muted)
        XCTAssertEqual(stream.last.volume, 0.25)
        rack.profile.routing.provideVolume = false
        XCTAssertFalse(stream.last.muted)
        XCTAssertEqual(stream.last.volume, 1)
        rack.profile.routing.provideMute = true
        XCTAssertTrue(stream.last.muted)
        stream.samples.clipped = true
        XCTAssertEqual(rack.meters()?.clipped, true)
        rack.clearClip()
        XCTAssertEqual(rack.meters()?.clipped, false)
        rack.profile.tuning = AudioTuning()
        XCTAssertTrue(stream.last.muted)
        XCTAssertEqual(rack.profile.level, 0.5)
    }

    @MainActor func testCombinedVolumeKeepsManualComponentsUntilAdjusted() async throws {
        let rack = device()
        rack.profile.routing.explicit = true
        rack.profile.level = 0.3
        rack.profile.mapping.curve = 3
        rack.syncHardware(level: 0.6, writable: true)
        rack.start()
        let stream = try XCTUnwrap(started.first)
        XCTAssertNil(rack.combinedPosition)
        XCTAssertEqual(stream.last.logicalVolume, -1)
        XCTAssertEqual(try XCTUnwrap(rack.applyCombined(0.1)), 0.05)
        XCTAssertEqual(stream.last.volume, 0.125)
        rack.syncHardware(level: 0.05, writable: true)
        XCTAssertEqual(try XCTUnwrap(rack.combinedPosition), 0.1, accuracy: 0.001)
        XCTAssertNil(rack.applyCombined(0.07))
        rack.syncHardware(level: nil, writable: false)
        XCTAssertNil(rack.applyCombined(0.1))
        XCTAssertEqual(rack.combinedPosition, 0.1)
        XCTAssertEqual(stream.last.volume, 0.125)
        XCTAssertTrue(rack.route(hardwareMute: false).missingHardware)
    }

    @MainActor func testFailureDuringStartDiscardsReturnedSession() async throws {
        var playback: FakePlayback?
        let rack = SoftwareAudioRack(device: 44, uid: "interrupted", name: "测试输出", defaults: defaults) {
            _, _, parameters, failure in
            let session = FakePlayback(parameters, failure: failure)
            playback = session
            failure("启动时断开")
            return session
        }
        rack.start()
        XCTAssertEqual(rack.failure, "启动时断开")
        XCTAssertNil(rack.meters())
        XCTAssertEqual(try XCTUnwrap(playback).stops, 1)
        rack.stop()
        XCTAssertEqual(playback?.stops, 1)
    }

    @MainActor func testStartFailurePreservesSoftwareRoutingAndNeverReportsRunning() async throws {
        let rack = SoftwareAudioRack(device: 44, uid: "blocked", name: "测试输出", defaults: defaults) {
            _, _, _, _ in throw CocoaError(.fileReadNoPermission)
        }
        rack.profile.routing.preferHardware = false
        rack.start()
        XCTAssertFalse(rack.running)
        XCTAssertNotNil(rack.failure)
        XCTAssertTrue(rack.route(hardwareMute: true).softwareMute)
        XCTAssertFalse(rack.route(hardwareMute: true).muteAvailable)
    }
}
