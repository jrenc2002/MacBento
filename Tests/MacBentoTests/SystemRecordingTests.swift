/**
 * [INPUT]: 合成双屏坐标、默认录屏画质、系统声音与麦克风选项、流录制授权闭包以及乱序的录屏事件。
 * [OUTPUT]: 验证单次录制边界、画面裁剪、音频身份、手动与限时停止、系统中断、迟到回调和音轨告警。
 * [POS]: 仅构造内存配置和纯事件。不启动录屏，不枚举屏幕，不申请权限，不读写媒体。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import ScreenCaptureKit
import XCTest
@testable import MacBento

final class SystemRecordingTests: XCTestCase {
    private let main = CaptureDisplay(id: 1, uuid: "A", name: "主屏", frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                      primary: true, mirrored: false)
    private let left = CaptureDisplay(id: 2, uuid: "B", name: "副屏", frame: CGRect(x: -1280, y: -300, width: 1280, height: 720),
                                      primary: false, mirrored: false)
    private let area = CGRect(x: -1178, y: -272, width: 400, height: 250)

    private func plan(_ action: CaptureAction, microphone: Bool = false) -> CapturePlan {
        CapturePlan(action, delay: 3, clipboard: true, options: .init(duration: 15, showClicks: true),
                    origin: .panel(microphone: microphone, systemAudio: true), display: left)
    }

    func testSystemSoundIsExplicitAndCanNeverFallBackToSilentCommand() {
        let options = CaptureOptions.load(["systemAudio": true])
        XCTAssertNil(options.dictionary["systemAudio"])
        for action in CaptureAction.allCases {
            let quick = CapturePlan(action, delay: 0, clipboard: false, options: options)
            let microphone = CapturePlan(action, delay: 0, clipboard: false, origin: .panel(microphone: true))
            XCTAssertFalse(quick.usesSystemAudio)
            XCTAssertFalse(microphone.usesSystemAudio)
            XCTAssertFalse(plan(action).usesMicrophone)
            XCTAssertEqual(plan(action).usesSystemAudio, action.recording)
            XCTAssertEqual(plan(action, microphone: true).usesMicrophone, action.recording)
            if action.recording {
                let plan = plan(action)
                XCTAssertEqual(plan.directory, .moviesDirectory)
                XCTAssertEqual(plan.delay, 3)
                XCTAssertThrowsError(try plan.arguments(file: URL(fileURLWithPath: "/tmp/example.mov"),
                                                        area: area, displays: [main, left]))
            }
        }
    }

    @MainActor func testSystemSoundOnlyNeverReadsInputOrPromptsForMicrophone() async throws {
        let input = RecordingMicrophone(hasUsage: { XCTFail(); return false }, status: { XCTFail(); return .denied },
                                        request: { XCTFail(); return false }, defaultInput: { XCTFail(); return nil })
        let value = try await input.authorize(for: plan(.recordArea))
        XCTAssertNil(value)
        var prompts = 0
        let request = { prompts += 1; return false }
        let quick = CapturePlan(.recordScreen, delay: 0, clipboard: false)
        XCTAssertNoThrow(try quick.authorizeStreamRecording(available: false, request: request))
        XCTAssertThrowsError(try plan(.recordScreen).authorizeStreamRecording(available: false, request: request))
        XCTAssertEqual(prompts, 0)
        XCTAssertThrowsError(try plan(.recordScreen).authorizeStreamRecording(available: true, request: request))
        XCTAssertEqual(prompts, 1)
        XCTAssertNoThrow(try plan(.recordArea).authorizeStreamRecording(available: true) { true })
    }

    func testSecondaryDisplaySelectionIsBoundToOriginalIdentity() throws {
        let video = try SystemRecordingPlan(plan(.recordScreen), area: nil, displays: [main, left])
        XCTAssertEqual(video.region.display, left)
        XCTAssertEqual(video.region.local, CGRect(origin: .zero, size: left.frame.size))
        XCTAssertEqual(video.duration, 15)
        let replacement = CaptureDisplay(id: left.id, uuid: "C", name: left.name, frame: left.frame,
                                         primary: false, mirrored: false)
        XCTAssertThrowsError(try SystemRecordingPlan(plan(.recordScreen), area: nil, displays: [main, replacement]))
        XCTAssertThrowsError(try SystemRecordingPlan(plan(.recordScreen), area: nil, displays: [main]))
        XCTAssertThrowsError(try SystemRecordingPlan(plan(.recordScreen), area: area, displays: [main, left]))
        XCTAssertThrowsError(try SystemRecordingPlan(plan(.captureArea), area: area, displays: [main, left]))
    }

    func testAreaChoosesContainingDisplayBeforeCountdownAndNeverSpansDisplays() throws {
        let video = try SystemRecordingPlan(plan(.recordArea), area: area, displays: [main, left])
        XCTAssertEqual(video.region.display, left)
        XCTAssertEqual(video.region.local, CGRect(x: 102, y: 28, width: 400, height: 250))
        XCTAssertFalse(video.region.display.available(in: [main]))
        let split = CGRect(x: -50, y: 10, width: 100, height: 100)
        for rect in [split, .zero, .null] {
            XCTAssertThrowsError(try SystemRecordingPlan(plan(.recordArea), area: rect, displays: [main, left]))
        }
        XCTAssertThrowsError(try SystemRecordingPlan(plan(.recordArea), area: nil, displays: [main, left]))
    }

    #if compiler(>=6.0)
    func testStreamHasBoundedOutputAndExplicitIndependentAudioSources() throws {
        guard #available(macOS 15, *) else { throw XCTSkip("系统录音配置需要 macOS 15") }
        let video = try SystemRecordingPlan(plan(.recordArea), area: area, displays: [left])
        let config = try video.configuration(scale: 2, microphone: nil)
        XCTAssertTrue(config.capturesAudio)
        XCTAssertFalse(config.captureMicrophone)
        XCTAssertNil(config.microphoneCaptureDeviceID)
        XCTAssertTrue(config.showMouseClicks)
        XCTAssertEqual(config.pixelFormat, kCVPixelFormatType_32BGRA)
        XCTAssertEqual(config.sourceRect, video.region.local)
        XCTAssertEqual(config.width, 800)
        XCTAssertEqual(config.height, 500)
        XCTAssertLessThanOrEqual(config.queueDepth, 3)
        XCTAssertThrowsError(try video.configuration(scale: .nan, microphone: nil))
        XCTAssertThrowsError(try video.configuration(scale: 1, microphone: "unrequested"))
        let both = try SystemRecordingPlan(plan(.recordScreen, microphone: true), area: nil, displays: [left])
        XCTAssertThrowsError(try both.configuration(scale: 1, microphone: nil))
        XCTAssertThrowsError(try both.configuration(scale: 1, microphone: ""))
        let mixed = try both.configuration(scale: 8, microphone: "input-id")
        XCTAssertTrue(mixed.capturesAudio)
        XCTAssertTrue(mixed.captureMicrophone)
        XCTAssertEqual(mixed.microphoneCaptureDeviceID, "input-id")
        XCTAssertEqual(mixed.width % 2, 0)
        XCTAssertEqual(mixed.height % 2, 0)
        XCTAssertLessThanOrEqual(mixed.width * mixed.height, ScreenRegion.maxPixels)
    }
    #endif

    func testStopRequiresBothStreamShutdownAndFinalizedMovieInEitherOrder() {
        for fileFirst in [false, true] {
            var state = SystemRecordingState()
            XCTAssertEqual(state.receive(.began), [.showRecording])
            XCTAssertEqual(state.receive(.began), [])
            XCTAssertEqual(state.receive(.stop), [.stopStream])
            XCTAssertEqual(state.receive(.stop), [])
            XCTAssertEqual(state.receive(.began), [])
            XCTAssertEqual(state.receive(fileFirst ? .finalized(true) : .stopped(true)), [])
            XCTAssertEqual(state.receive(fileFirst ? .stopped(true) : .finalized(true)), [.complete(0)])
            XCTAssertEqual(state.receive(.timeout), [])
            XCTAssertEqual(state.receive(.finalized(false)), [])
        }
    }

    func testStartFailureCancellationAndMissingCallbacksCannotLeaveLiveSession() {
        var failed = SystemRecordingState()
        XCTAssertEqual(failed.receive(.startFailed), [.complete(1)])
        XCTAssertEqual(failed.receive(.began), [])
        var cancelled = SystemRecordingState()
        XCTAssertEqual(cancelled.receive(.stop), [.stopStream])
        XCTAssertEqual(cancelled.receive(.began), [])
        XCTAssertEqual(cancelled.receive(.timeout), [.complete(1)])
        var stalled = SystemRecordingState()
        XCTAssertEqual(stalled.receive(.timeout), [.stopStream])
        XCTAssertEqual(stalled.receive(.stopped(true)), [])
        XCTAssertEqual(stalled.receive(.finalized(true)), [.complete(1)])
    }

    func testRecordingFailureStopsStreamAndUnexpectedStreamStopWaitsForMovie() {
        var failure = SystemRecordingState()
        XCTAssertEqual(failure.receive(.began), [.showRecording])
        XCTAssertEqual(failure.receive(.finalized(false)), [.stopStream])
        XCTAssertEqual(failure.receive(.stopped(true)), [.complete(1)])
        var interrupted = SystemRecordingState()
        XCTAssertEqual(interrupted.receive(.began), [.showRecording])
        XCTAssertEqual(interrupted.receive(.stopped(false)), [.waitForFile])
        XCTAssertEqual(interrupted.receive(.finalized(true)), [.complete(1)])
        var limited = SystemRecordingState()
        XCTAssertEqual(limited.receive(.began), [.showRecording])
        XCTAssertEqual(limited.receive(.timeout), [.stopStream])
        XCTAssertEqual(limited.receive(.finalized(true)), [])
        XCTAssertEqual(limited.receive(.stopped(true)), [.complete(0)])
    }

    func testSystemAudioWarningDoesNotSuggestGrantingUnneededMicrophoneAccess() {
        let missing = RecordingAudioTrack.missing.message(exitCode: 0, systemAudio: true)
        XCTAssertTrue(missing.contains("系统声音"))
        XCTAssertFalse(missing.contains("麦克风"))
        XCTAssertTrue(RecordingAudioTrack.present.message(exitCode: 1, systemAudio: true).contains("意外结束"))
    }
}
