/**
 * [INPUT]: 模拟横竖屏、负坐标、选区和授权回调。ScreenCaptureKit 只生成内存配置。
 * [OUTPUT]: 验证单次画质、帧率上限、等比画布、菜单默认参数和音源隔离。
 * [POS]: 离线复核直接录屏决策。不访问实际设备、窗口、媒体或剪贴板。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import ScreenCaptureKit
import XCTest
@testable import MacBento

final class RecordingQualityTests: XCTestCase {
    private let movie = URL(fileURLWithPath: "/tmp/example.mov")
    private let left = CaptureDisplay(id: 7, uuid: "L", name: "左屏",
                                      frame: CGRect(x: -2560, y: -1440, width: 2560, height: 1440),
                                      primary: false, mirrored: false)
    private let area = CGRect(x: -2540, y: -1410, width: 400, height: 300)

    private func plan(_ quality: RecordingQuality, action: CaptureAction = .recordScreen,
                      audio: Bool = false, microphone: Bool = false) -> CapturePlan {
        CapturePlan(action, delay: 3, clipboard: false, options: .init(duration: 15),
                    origin: .panel(microphone: microphone, systemAudio: audio, quality: quality), display: left)
    }

    func testDefaultPanelAndQuickActionsKeepSystemCommand() throws {
        for action in [CaptureAction.recordArea, .recordScreen] {
            let options = CaptureOptions.load(["frameRate": 60, "resolution": 720, "duration": 15])
            XCTAssertNil(options.dictionary["frameRate"])
            XCTAssertNil(options.dictionary["resolution"])
            let quick = CapturePlan(action, delay: 3, clipboard: false, options: options)
            let panel = plan(.init(), action: action)
            XCTAssertFalse(quick.usesStreamRecording)
            XCTAssertFalse(panel.usesStreamRecording)
            XCTAssertFalse(plan(.init(), action: action, microphone: true).usesStreamRecording)
            let rect = "-R-2540,-1410,400,300"
            XCTAssertEqual(try panel.arguments(file: movie, area: area, displays: [left]),
                           ["-v", action == .recordArea ? rect : "-R-2560,-1440,2560,1440", "-V", "15", movie.path])
            XCTAssertEqual(try quick.arguments(file: movie, area: area),
                           ["-v", action == .recordArea ? rect : "-D1", "-V", "15", movie.path])
        }
    }

    func testCustomQualityIsOnlyForPanelRecordingAndCannotFallBackToCommand() throws {
        let custom = RecordingQuality(frameRate: .fps24, resolution: .hd)
        for action in CaptureAction.allCases {
            let chosen = plan(custom, action: action)
            XCTAssertEqual(chosen.usesStreamRecording, action.recording)
            XCTAssertEqual(chosen.quality, action.recording ? custom : .init())
            XCTAssertFalse(chosen.usesSystemAudio)
            XCTAssertFalse(chosen.usesMicrophone)
            if action.recording {
                XCTAssertThrowsError(try chosen.arguments(file: movie, area: area, displays: [left]))
            } else {
                XCTAssertEqual(try chosen.arguments(file: movie, displays: [left]),
                               try plan(.init(), action: action).arguments(file: movie, displays: [left]))
            }
        }
        XCTAssertFalse(plan(.init()).usesStreamRecording)
    }

    @MainActor func testSilentQualityChecksScreenPermissionOnlyWhenRequested() async throws {
        let silent = plan(.init(frameRate: .fps30))
        XCTAssertTrue(silent.usesStreamRecording)
        var calls = 0
        let request = { calls += 1; return false }
        XCTAssertNoThrow(try plan(.init()).authorizeStreamRecording(available: false, request: request))
        XCTAssertThrowsError(try silent.authorizeStreamRecording(available: false, request: request))
        XCTAssertEqual(calls, 0)
        XCTAssertThrowsError(try silent.authorizeStreamRecording(available: true, request: request))
        XCTAssertEqual(calls, 1)
        let input = RecordingMicrophone(hasUsage: { XCTFail(); return false }, status: { XCTFail(); return .denied },
                                        request: { XCTFail(); return false }, defaultInput: { XCTFail(); return nil })
        let value = try await input.authorize(for: silent)
        XCTAssertNil(value)
    }

    #if compiler(>=6.0)
    func testRateLimitDoesNotChangeResolutionOrEnableAudio() throws {
        guard #available(macOS 15, *) else { throw XCTSkip("自定画质需要 macOS 15") }
        for rate in [RecordingQuality.FrameRate.fps15, .fps24, .fps30, .fps60] {
            let request = plan(.init(frameRate: rate))
            let video = try SystemRecordingPlan(request, area: nil, displays: [left])
            let config = try video.configuration(scale: 1, microphone: nil)
            XCTAssertEqual(config.minimumFrameInterval, CMTime(value: 1, timescale: rate.rawValue))
            XCTAssertEqual(config.width, 2560)
            XCTAssertEqual(config.height, 1440)
            XCTAssertEqual(config.queueDepth, 3)
            XCTAssertFalse(config.capturesAudio)
            XCTAssertFalse(config.captureMicrophone)
            XCTAssertEqual(video.statusTitle, "◉ 停止录屏")
            XCTAssertEqual(video.duration, 15)
        }
    }

    func testEverySizeFitsHiDPIAndLimitsFrameRateByDefault() throws {
        guard #available(macOS 15, *) else { throw XCTSkip("自定画质需要 macOS 15") }
        let sizes: [(RecordingQuality.Resolution, Int, Int)] = [
            (.hd, 1280, 720), (.fullHD, 1920, 1080), (.quadHD, 2560, 1440), (.ultraHD, 3840, 2160)
        ]
        for (size, width, height) in sizes {
            let video = try SystemRecordingPlan(plan(.init(resolution: size)), area: nil, displays: [left])
            let config = try video.configuration(scale: 2, microphone: nil)
            XCTAssertEqual(config.width, width)
            XCTAssertEqual(config.height, height)
            XCTAssertEqual(config.sourceRect, CGRect(origin: .zero, size: left.frame.size))
            XCTAssertEqual(config.minimumFrameInterval, CMTime(value: 1, timescale: 30))
            XCTAssertTrue(config.preservesAspectRatio)
            XCTAssertTrue(config.scalesToFit)
        }
    }

    func testPortraitSquareWideAndSmallCropsPreserveSourceWithoutUpscaling() throws {
        guard #available(macOS 15, *) else { throw XCTSkip("自定画质需要 macOS 15") }
        let request = plan(.init(resolution: .fullHD), action: .recordArea)
        let sizes = [(720, 1280, 1080, 1920), (1200, 1200, 1080, 1080), (1600, 1000, 1728, 1080),
                     (2400, 600, 1920, 480), (400, 300, 800, 600), (900, 1200, 1080, 1440)]
        for (w, h, width, height) in sizes {
            let rect = CGRect(x: -2540, y: -1410, width: w, height: h)
            let video = try SystemRecordingPlan(request, area: rect, displays: [left])
            let config = try video.configuration(scale: 2, microphone: nil)
            XCTAssertEqual(config.sourceRect, CGRect(x: 20, y: 30, width: w, height: h))
            XCTAssertEqual(config.width, width)
            XCTAssertEqual(config.height, height)
        }
    }

    func testFractionalScaleRoundsEvenAndRejectsUnreadableThinOutput() throws {
        guard #available(macOS 15, *) else { throw XCTSkip("自定画质需要 macOS 15") }
        let request = plan(.init(resolution: .hd), action: .recordArea)
        let odd = CGRect(x: -2540, y: -1410, width: 101, height: 81)
        let video = try SystemRecordingPlan(request, area: odd, displays: [left])
        let config = try video.configuration(scale: 1.5, microphone: nil)
        XCTAssertEqual(config.width, 150)
        XCTAssertEqual(config.height, 120)
        XCTAssertThrowsError(try video.configuration(scale: .infinity, microphone: nil))
        let thin = CGRect(x: -2540, y: -1410, width: 2400, height: 16)
        let invalid = try SystemRecordingPlan(request, area: thin, displays: [left])
        XCTAssertThrowsError(try invalid.configuration(scale: 1, microphone: nil))
    }

    func testAllAudioSelectionsRemainIndependentOfQuality() throws {
        guard #available(macOS 15, *) else { throw XCTSkip("自定画质需要 macOS 15") }
        for system in [false, true] {
            for microphone in [false, true] {
                let request = plan(.init(frameRate: .fps60, resolution: .hd), audio: system, microphone: microphone)
                let video = try SystemRecordingPlan(request, area: nil, displays: [left])
                let config = try video.configuration(scale: 2, microphone: microphone ? "input" : nil)
                XCTAssertEqual(config.capturesAudio, system)
                XCTAssertEqual(config.captureMicrophone, microphone)
                XCTAssertEqual(config.microphoneCaptureDeviceID, microphone ? "input" : nil)
                XCTAssertEqual(video.statusTitle.contains("系统声音"), system)
                XCTAssertEqual(video.statusTitle.contains("麦克风"), microphone)
                XCTAssertThrowsError(try video.configuration(scale: 2, microphone: microphone ? nil : "input"))
            }
        }
        let original = try SystemRecordingPlan(plan(.init(), audio: true), area: nil, displays: [left])
        let config = try original.configuration(scale: 1, microphone: nil)
        XCTAssertTrue(config.capturesAudio)
        XCTAssertEqual(config.minimumFrameInterval, CMTime(value: 1, timescale: 30))
        XCTAssertEqual(config.width, 2560)
        XCTAssertEqual(config.height, 1440)
    }
    #endif
}
