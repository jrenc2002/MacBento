/**
 * [INPUT]: 合成桌面、内存偏好及调光状态、模拟选区、带空格的临时路径和固定时刻。
 * [OUTPUT]: 核对格式、指针、阴影、录制时限与系统工具栏隔离。覆盖调光恢复、倒计时、选区和同名保护。
 * [POS]: 离线验证 CapturePlan 和调光遮罩生命周期。不打开窗口、读取桌面或写剪贴板。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class CaptureTests: XCTestCase {
    let png = URL(fileURLWithPath: "/tmp/空 格 $() ; 截图.png")
    let mov = URL(fileURLWithPath: "/tmp/录 屏.mov")

    func testHideShadesRequiresOptInAndStillCapture() {
        let stills: [CaptureAction] = [.captureScreen, .captureArea, .captureWindow]
        for action in CaptureAction.allCases {
            for copy in [true, false] {
                let standard = CapturePlan(action, delay: 0, clipboard: copy)
                XCTAssertFalse(standard.hideShades)
                let optedIn = CapturePlan(action, delay: 5, clipboard: copy, hideShades: true)
                XCTAssertEqual(optedIn.hideShades, stills.contains(action))
            }
        }
    }

    @MainActor func testShadeRestoreUsesCurrentScreensAndLatestBrightness() async {
        let shades = ShadeVisibility()
        var levels = [1: 0.6, 2: 0.7, 3: 0.5]
        var visible = levels
        let refresh = { visible = shades.hidden ? [:] : levels.filter { $0.value < 1 } }
        await shades.whileHidden(refresh: refresh) {
            XCTAssertTrue(visible.isEmpty)
            XCTAssertEqual(levels[1], 0.6)
            levels[1] = 0.3
            levels[2] = 1
            levels[3] = nil
            levels[4] = 0.2
            refresh()
            XCTAssertTrue(visible.isEmpty)
        }
        XCTAssertFalse(shades.hidden)
        XCTAssertEqual(visible, [1: 0.3, 4: 0.2])
    }

    @MainActor func testShadeRestoreAfterLaunchFailureAndCancellation() async {
        for error: Error in [CaptureError.unavailable, CancellationError()] {
            let shades = ShadeVisibility()
            var events = [Bool]()
            do {
                try await shades.whileHidden(refresh: { events.append(shades.hidden) }) {
                    XCTAssertTrue(shades.hidden)
                    throw error
                }
                XCTFail("未传播启动错误或取消")
            } catch {
                XCTAssertFalse(shades.hidden)
                XCTAssertEqual(events, [true, false])
            }
        }
    }

    func testScreenshotTargetsAndArguments() throws {
        for (action, flags): (CaptureAction, [String]) in [
            (.captureScreen, ["-m"]), (.captureArea, ["-i", "-s"]), (.captureWindow, ["-i", "-w"])
        ] {
            let disk = CapturePlan(action, delay: 0, clipboard: false)
            XCTAssertEqual(disk.directory, .picturesDirectory)
            XCTAssertEqual(try disk.arguments(file: png), flags + ["-t", "png", png.path])
            XCTAssertThrowsError(try disk.arguments(file: nil))
            let copy = CapturePlan(action, delay: 0, clipboard: true)
            XCTAssertNil(copy.directory)
            XCTAssertEqual(try copy.arguments(file: nil), flags + ["-t", "png", "-c"])
        }
    }

    func testScreenshotFileTypeMatchesExtensionAndCommand() throws {
        let directory = FileManager.default.temporaryDirectory
        for (format, suffix): (CaptureOptions.Format, String) in [(.png, "png"), (.jpeg, "jpg"), (.tiff, "tiff")] {
            for action: CaptureAction in [.captureScreen, .captureArea, .captureWindow] {
                let plan = CapturePlan(action, delay: 0, clipboard: false, options: .init(format: format))
                let file = try plan.newFile(in: directory)
                XCTAssertEqual(file.pathExtension, suffix)
                let args = try plan.arguments(file: file)
                XCTAssertEqual(Array(args.suffix(3)), ["-t", suffix, file.path])
            }
        }
    }

    func testPointerAndShadowFlagsStayWithinSupportedModes() throws {
        let options = CaptureOptions(format: .jpeg, includePointer: true, includeShadow: false, duration: 30)
        for (action, flags): (CaptureAction, [String]) in [
            (.captureScreen, ["-m", "-C"]), (.captureArea, ["-i", "-s"]), (.captureWindow, ["-i", "-w", "-o"])
        ] {
            let disk = CapturePlan(action, delay: 3, clipboard: false, options: options)
            let file = try disk.newFile(in: FileManager.default.temporaryDirectory)
            XCTAssertEqual(try disk.arguments(file: file), flags + ["-t", "jpg", file.path])
            let copy = CapturePlan(action, delay: 3, clipboard: true, options: options)
            XCTAssertEqual(try copy.arguments(file: nil), flags + ["-t", "png", "-c"])
        }
    }

    func testRecordingDurationIsIndependentOfCountdownAndStillOptions() throws {
        let rect = CGRect(x: 10, y: 80, width: 800, height: 500)
        for limit in CaptureOptions.durations where limit > 0 {
            let options = CaptureOptions(format: .tiff, includePointer: true, includeShadow: false, duration: limit)
            for (action, target): (CaptureAction, String) in [(.recordScreen, "-D1"), (.recordArea, "-R10,80,800,500")] {
                let plan = CapturePlan(action, delay: 5, clipboard: true, hideShades: true, options: options)
                XCTAssertEqual(plan.delay, 5)
                XCTAssertFalse(plan.hideShades)
                XCTAssertEqual(try plan.newFile(in: FileManager.default.temporaryDirectory).pathExtension, "mov")
                XCTAssertEqual(try plan.arguments(file: mov, area: rect),
                               ["-v", target, "-V", String(limit), mov.path])
            }
        }
    }

    func testOptionsRoundTripFallbackAndSnapshot() throws {
        XCTAssertEqual(CaptureOptions.load(nil), CaptureOptions())
        XCTAssertEqual(CaptureOptions.load(["format": "svg", "duration": -1]), CaptureOptions())
        var options = CaptureOptions(format: .jpeg, includePointer: true, includeShadow: false, duration: 30)
        XCTAssertEqual(CaptureOptions.load(options.dictionary), options)
        let plan = CapturePlan(.recordScreen, delay: 0, clipboard: false, options: options)
        options.duration = 0
        XCTAssertEqual(try plan.arguments(file: mov), ["-v", "-D1", "-V", "30", mov.path])
        let next = CapturePlan(.recordScreen, delay: 0, clipboard: false, options: options)
        XCTAssertEqual(try next.arguments(file: mov), ["-v", "-D1", mov.path])
    }

    func testNoMicrophoneClipboardOrInteractiveFlagDuringRecording() throws {
        let main = CapturePlan(.recordScreen, delay: 3, clipboard: true)
        XCTAssertEqual(main.directory, .moviesDirectory)
        XCTAssertEqual(try main.arguments(file: mov), ["-v", "-D1", mov.path])
        let crop = CapturePlan(.recordArea, delay: 0, clipboard: true)
        XCTAssertEqual(crop.directory, .moviesDirectory)
        let rect = CGRect(x: -1100, y: -70, width: 900, height: 630)
        XCTAssertEqual(try crop.arguments(file: mov, area: rect), ["-v", "-R-1100,-70,900,630", mov.path])
        XCTAssertThrowsError(try crop.arguments(file: nil, area: rect))
        XCTAssertThrowsError(try crop.arguments(file: mov))
        XCTAssertThrowsError(try crop.arguments(file: mov, area: .infinite))
        XCTAssertThrowsError(try crop.arguments(file: mov, area: .zero))
    }

    func testToolbarDefersToSystemSettings() throws {
        let options = CaptureOptions(format: .tiff, includePointer: true, includeShadow: false, duration: 30)
        let toolbar = CapturePlan(.captureToolbar, delay: 5, clipboard: true, hideShades: true, options: options)
        XCTAssertNil(toolbar.directory)
        XCTAssertEqual(toolbar.delay, 0)
        XCTAssertFalse(toolbar.clipboard)
        XCTAssertEqual(try toolbar.arguments(file: nil), ["-i", "-U", "-p"])
        XCTAssertEqual(Set(CaptureAction.allCases.map(\.title)).count, 6)
    }

    func testDelayClampsToOffForUnrecognizedPreference() {
        for value in [-1, 0, 3, 5, 6, 10, Int.max] {
            let plan = CapturePlan(.recordArea, delay: value, clipboard: false)
            XCTAssertEqual(plan.delay, [3, 5, 10].contains(value) ? value : 0)
        }
    }

    func testAreaOnUpperAndLowerDisplays() {
        let upper = CGRect(x: -1500, y: 920, width: 1500, height: 1040)
        let lower = CGRect(x: 0, y: -1000, width: 1920, height: 1000)
        let from = CGPoint(x: 315, y: 497), to = CGPoint(x: 26.5, y: 41.5)
        XCTAssertEqual(CapturePlan.area(from: from, to: to, on: upper, primaryTop: 920),
                       CGRect(x: -1473, y: -998, width: 288, height: 454))
        XCTAssertEqual(CapturePlan.area(from: to, to: from, on: lower, primaryTop: 920),
                       CGRect(x: 27, y: 962, width: 288, height: 454))
    }

    func testAreaStaysWithinOriginatingScreenAndRejectsTinyDrags() {
        let screen = CGRect(x: 0, y: 0, width: 1601, height: 900)
        XCTAssertEqual(CapturePlan.area(from: CGPoint(x: -1, y: -1), to: CGPoint(x: 2000, y: 1000),
                                        on: screen, primaryTop: 900),
                       CGRect(x: 0, y: 0, width: 1600, height: 900))
        XCTAssertNil(CapturePlan.area(from: .zero, to: CGPoint(x: 15, y: 20), on: screen, primaryTop: 900))
        XCTAssertNil(CapturePlan.area(from: .zero, to: .zero, on: screen, primaryTop: 900))
    }

    func testDuplicateNameLeavesExistingFileAlone() throws {
        let plan = CapturePlan(.captureArea, delay: 0, clipboard: false)
        let id = UUID(), date = Date(timeIntervalSince1970: 12345)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(id.uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = try plan.newFile(in: folder, id: id, date: date)
        XCTAssertEqual(first.pathExtension, "png")
        let bytes = Data([13, 17, 19])
        try bytes.write(to: first, options: .withoutOverwriting)
        XCTAssertThrowsError(try plan.newFile(in: folder, id: id, date: date))
        XCTAssertEqual(try Data(contentsOf: first), bytes)
        XCTAssertNotEqual(try plan.newFile(in: folder, date: date), first)
        let video = CapturePlan(.recordArea, delay: 0, clipboard: false)
        XCTAssertEqual(try video.newFile(in: folder).pathExtension, "mov")
    }
}
