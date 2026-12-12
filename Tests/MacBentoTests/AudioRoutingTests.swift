/**
 * [INPUT]: 合成硬件能力、会话状态与音量偏好。
 * [OUTPUT]: 验证音量和静音各自回退、显式选择、会话失败与零音量策略。
 * [POS]: 不调用 Core Audio。只验证菜单与快捷键共用的决策。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class AudioRoutingTests: XCTestCase {
    func testHardwarePriorityIsIndependentForMuteAndVolume() {
        var settings = AudioRouting()
        let mixed = settings.resolve(requested: true, running: true, hardwareVolume: true, hardwareMute: false)
        XCTAssertEqual(mixed.volume, .hardware)
        XCTAssertTrue(mixed.softwareMute)
        XCTAssertTrue(mixed.muteAvailable)
        let other = settings.resolve(requested: true, running: true, hardwareVolume: false, hardwareMute: true)
        XCTAssertEqual(other.volume, .software)
        XCTAssertFalse(other.softwareMute)
        settings.provideVolume = false
        settings.provideMute = true
        settings.preferHardware = false
        let muteOnly = settings.resolve(requested: true, running: true, hardwareVolume: true, hardwareMute: true)
        XCTAssertEqual(muteOnly.volume, .hardware)
        XCTAssertTrue(muteOnly.softwareMute)
    }

    func testStoppedAndFailedSoftwareAreDistinct() {
        var settings = AudioRouting()
        settings.preferHardware = false
        let failed = settings.resolve(requested: true, running: false, hardwareVolume: true, hardwareMute: true)
        XCTAssertEqual(failed.volume, .software)
        XCTAssertTrue(failed.softwareMute)
        XCTAssertFalse(failed.volumeAvailable)
        XCTAssertFalse(failed.muteAvailable)
        let stopped = settings.resolve(requested: false, running: false, hardwareVolume: true, hardwareMute: true)
        XCTAssertEqual(stopped.volume, .hardware)
        XCTAssertFalse(stopped.softwareMute)
        XCTAssertTrue(stopped.volumeAvailable)
    }

    func testExplicitChoiceDoesNotEnableDisabledSoftware() {
        var settings = AudioRouting()
        settings.explicit = true
        let partial = settings.resolve(requested: true, running: true, hardwareVolume: false, hardwareMute: false)
        XCTAssertEqual(partial.volume, .combined)
        XCTAssertTrue(partial.missingHardware)
        XCTAssertTrue(partial.volumeAvailable)
        settings.provideVolume = false
        let disabled = settings.resolve(requested: true, running: true, hardwareVolume: true, hardwareMute: true)
        XCTAssertFalse(disabled.volumeAvailable)
        XCTAssertFalse(disabled.muteAvailable)
        settings.useSoftwareMute = false
        settings.volumeMethod = .hardware
        let native = settings.resolve(requested: true, running: true, hardwareVolume: true, hardwareMute: true)
        XCTAssertFalse(native.softwareMute)
        XCTAssertTrue(native.muteAvailable && native.volumeAvailable)
    }

    func testOnlyMainAdjustmentsRequestMuteChanges() {
        var settings = AudioRouting()
        XCTAssertNil(settings.muteChange(at: 0.6))
        settings.explicit = true
        XCTAssertNil(settings.muteChange(at: 0))
        settings.muteAtZero = true
        XCTAssertEqual(settings.muteChange(at: 0), true)
        XCTAssertEqual(settings.muteChange(at: 0.25), false)
        settings.unmuteOnChange = false
        XCTAssertNil(settings.muteChange(at: 0.25))
        settings.volumeMethod = .software
        XCTAssertNil(settings.muteChange(at: 0))
    }
}
