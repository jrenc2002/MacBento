/**
 * [INPUT]: 合成录屏计划、内存偏好和模拟权限、设备与音轨读取器。
 * [OUTPUT]: 验证显示点击、单次录音、授权取消、输入变化和音轨告警。
 * [POS]: 仅测试录屏决策。不会请求权限、读取设备、打开窗口或写入媒体。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AVFoundation
import XCTest
@testable import MacBento

final class RecordingOptionTests: XCTestCase {
    private let movie = URL(fileURLWithPath: "/tmp/example.mov")
    private let area = CGRect(x: -200, y: 30, width: 140, height: 100)

    private func microphonePlan() -> CapturePlan {
        CapturePlan(.recordScreen, delay: 0, clipboard: false, origin: .panel(microphone: true))
    }

    func testClickPreferenceSurvivesButNoMicrophoneChoiceCanBeLoaded() throws {
        let options = CaptureOptions.load(["showClicks": true, "microphone": true, "duration": 30])
        XCTAssertTrue(options.showClicks)
        XCTAssertFalse(CaptureOptions().showClicks)
        XCTAssertNil(options.dictionary["microphone"])
        XCTAssertEqual(CaptureOptions.load(options.dictionary), options)
        let quick = CapturePlan(.recordScreen, delay: 0, clipboard: false, options: options)
        XCTAssertFalse(quick.usesMicrophone)
        XCTAssertEqual(try quick.arguments(file: movie), ["-v", "-D1", "-k", "-V", "30", movie.path])
    }

    func testPanelOnlyMicrophoneAndClickCombinationsRetainOneRecordingRequest() throws {
        for action: CaptureAction in [.recordArea, .recordScreen] {
            let target = action == .recordArea ? "-R-200,30,140,100" : "-D1"
            for clicks in [true, false] {
                let options = CaptureOptions(duration: 15, showClicks: clicks)
                for microphone in [true, false] {
                    let plan = CapturePlan(action, delay: 3, clipboard: true, options: options,
                                           origin: .panel(microphone: microphone))
                    var expected = ["-v", target]
                    if clicks { expected.append("-k") }
                    if microphone { expected.append("-g") }
                    expected += ["-V", "15", movie.path]
                    XCTAssertEqual(try plan.arguments(file: movie, area: area), expected)
                    let next = CapturePlan(action, delay: 3, clipboard: true, options: options)
                    XCTAssertFalse(try next.arguments(file: movie, area: area).contains("-g"))
                }
            }
        }
    }

    func testScreenshotAndToolbarIgnoreVideoOptions() throws {
        for action in CaptureAction.allCases where !action.recording {
            let plan = CapturePlan(action, delay: 0, clipboard: true, options: .init(showClicks: true),
                                   origin: .panel(microphone: true))
            let baseline = CapturePlan(action, delay: 0, clipboard: true)
            XCTAssertFalse(plan.usesMicrophone)
            XCTAssertEqual(try plan.arguments(file: nil), try baseline.arguments(file: nil))
        }
    }

    @MainActor func testSilentCaptureNeverConsultsMicrophone() async throws {
        let access = RecordingMicrophone(
            hasUsage: { XCTFail(); return false }, status: { XCTFail(); return .denied },
            request: { XCTFail(); return false }, defaultInput: { XCTFail(); return nil }
        )
        for action in CaptureAction.allCases {
            let plan = CapturePlan(action, delay: 0, clipboard: false)
            let input = try await access.authorize(for: plan)
            XCTAssertNil(input)
        }
    }

    @MainActor func testPermissionGrantedOnceAndDefaultInputCheckedAgain() async throws {
        var permission = AVAuthorizationStatus.notDetermined
        var input: String? = "A"
        var prompts = 0
        let access = RecordingMicrophone(hasUsage: { true }, status: { permission }, request: {
            prompts += 1
            permission = .authorized
            return true
        }, defaultInput: { input })
        let authorized = try await access.authorize(for: microphonePlan())
        let device = try XCTUnwrap(authorized)
        XCTAssertEqual(device, "A")
        try access.verify(device)
        _ = try await access.authorize(for: microphonePlan())
        XCTAssertEqual(prompts, 1)
        input = "B"
        XCTAssertThrowsError(try access.verify(device)) { XCTAssertEqual($0 as? RecordingMicrophone.Issue, .changed) }
        input = nil
        XCTAssertThrowsError(try access.verify(device)) { XCTAssertEqual($0 as? RecordingMicrophone.Issue, .missing) }
        permission = .denied
        XCTAssertThrowsError(try access.verify(device)) { XCTAssertEqual($0 as? RecordingMicrophone.Issue, .denied) }
    }

    @MainActor func testPermissionFailuresNeverReadAnUnauthorizedDevice() async {
        for (status, configured, expected): (AVAuthorizationStatus, Bool, RecordingMicrophone.Issue) in [
            (.notDetermined, false, .unconfigured), (.notDetermined, true, .denied),
            (.denied, true, .denied), (.restricted, true, .restricted), (.authorized, true, .missing)
        ] {
            let access = RecordingMicrophone(hasUsage: { configured }, status: {
                XCTAssertTrue(configured)
                return status
            }, request: {
                XCTAssertTrue(configured && status == .notDetermined)
                return false
            }, defaultInput: {
                XCTAssertEqual(status, .authorized)
                return nil
            })
            do {
                _ = try await access.authorize(for: microphonePlan())
                XCTFail("权限或设备异常时不能录制")
            } catch {
                XCTAssertEqual(error as? RecordingMicrophone.Issue, expected)
            }
        }
    }

    @MainActor func testLateAuthorizationAfterCancellationNeverReadsInput() async {
        let access = RecordingMicrophone(hasUsage: { true }, status: { .notDetermined }, request: {
            withUnsafeCurrentTask { $0?.cancel() }
            return true
        }, defaultInput: { XCTFail("取消后不读取设备"); return "A" })
        let plan = microphonePlan()
        let task = Task { @MainActor in try await access.authorize(for: plan) }
        do {
            _ = try await task.value
            XCTFail("授权返回后必须保留取消状态")
        } catch { XCTAssertTrue(error is CancellationError) }
    }

    func testTrackPresenceAndReadErrorsHaveDistinctMessages() async {
        let present = await RecordingAudioTrack.check { true }
        let missing = await RecordingAudioTrack.check { false }
        let unreadable = await RecordingAudioTrack.check { throw CocoaError(.fileReadCorruptFile) }
        XCTAssertEqual(present, .present)
        XCTAssertEqual(missing, .missing)
        XCTAssertEqual(unreadable, .unreadable)
        XCTAssertTrue(missing.message(exitCode: 0).contains("未找到音轨"))
        XCTAssertTrue(unreadable.message(exitCode: 0).contains("无法读取音轨"))
        XCTAssertTrue(present.message(exitCode: 1).contains("意外结束"))
    }
}
