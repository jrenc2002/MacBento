/**
 * [INPUT]: 合成主屏、左上方副屏、镜像组和倒计时前后的桌面快照。
 * [OUTPUT]: 核对整屏目标、截屏与录屏参数、设备变更中断和快捷键隔离。
 * [POS]: 仅验证 CaptureDisplay 与 CapturePlan 的纯规则。不枚举真实屏幕或启动系统采集。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class CaptureDisplayTests: XCTestCase {
    private let main = CaptureDisplay(id: 5, uuid: "A", name: "内建",
                                      frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                      primary: true, mirrored: false)
    private let panel = CapturePlan.Origin.panel(microphone: true)
    private let file = URL(fileURLWithPath: "/tmp/整屏 测试.mov")

    private func external(id: UInt32 = 19, uuid: String = "B", left: CGFloat = -1920,
                          primary: Bool = false, mirrored: Bool = false) -> CaptureDisplay {
        CaptureDisplay(id: id, uuid: uuid, name: "外接",
                       frame: CGRect(x: left, y: -250, width: 1920, height: 1080),
                       primary: primary, mirrored: mirrored)
    }

    func testQuickActionsUseMainWhilePanelRequiresItsOwnChoice() throws {
        let screens = [external(), main]
        for action: CaptureAction in [.captureScreen, .recordScreen] {
            let quick = try CaptureDisplay.target(action, from: .quick, selected: external(), displays: screens)
            XCTAssertEqual(quick, main)
            let plan = CapturePlan(action, delay: 0, clipboard: false, display: quick)
            let args = try plan.arguments(file: file, displays: screens)
            XCTAssertTrue(args.contains(action.recording ? "-D1" : "-m"))
            XCTAssertEqual(try CaptureDisplay.target(action, from: panel, selected: external(), displays: screens),
                           external())
            XCTAssertThrowsError(try CaptureDisplay.target(action, from: panel, selected: nil, displays: screens))
            XCTAssertThrowsError(try CaptureDisplay.target(action, from: .quick, selected: nil, displays: [external()]))
        }
    }

    func testSelectedDesktopUsesWholeBoundsRegardlessOfEnumerationOrder() throws {
        let options = CaptureOptions(format: .jpeg, includePointer: true, duration: 30, showClicks: true)
        let photo = CapturePlan(.captureScreen, delay: 5, clipboard: true, hideShades: true,
                                options: options, origin: panel, display: external())
        let movie = CapturePlan(.recordScreen, delay: 3, clipboard: true,
                                options: options, origin: panel, display: external())
        for screens in [[main, external()], [external(), main]] {
            XCTAssertEqual(try photo.arguments(file: nil, displays: screens),
                           ["-R-1920,-250,1920,1080", "-C", "-t", "png", "-c"])
            XCTAssertTrue(photo.hideShades)
            XCTAssertEqual(try movie.arguments(file: file, displays: screens),
                           ["-v", "-R-1920,-250,1920,1080", "-k", "-g", "-V", "30", file.path])
        }
    }

    func testCountdownRejectsRemovalReassignmentMovementAndMirroring() {
        for action: CaptureAction in [.captureScreen, .recordScreen] {
            let plan = CapturePlan(action, delay: 10, clipboard: false, origin: panel, display: external())
            let changes = [external(id: 20), external(uuid: "C"), external(left: -2200),
                           external(primary: true), external(mirrored: true)]
            for screens in [[main]] + changes.map({ [main, $0] }) {
                XCTAssertThrowsError(try plan.arguments(file: file, displays: screens)) { error in
                    XCTAssertEqual(error as? CaptureError, .displayChanged)
                }
            }
        }
        let mainPlan = CapturePlan(.recordScreen, delay: 3, clipboard: false, display: main)
        XCTAssertThrowsError(try mainPlan.arguments(file: file, displays: [external(primary: true)]))
    }

    func testMirrorSourceIsOneDesktopAndAmbiguitiesAreRejected() throws {
        let source = external(mirrored: true)
        XCTAssertTrue(source.title.contains("镜像组"))
        XCTAssertTrue(source.available(in: [main, source]))
        let clone = external(id: 23, uuid: "C")
        XCTAssertFalse(source.available(in: [source, clone]))
        let repeated = external(id: 23, left: 1440)
        XCTAssertFalse(source.available(in: [source, repeated]))
        for display in [external(id: 0), external(uuid: ""), external(left: -1920.5), external(left: -1800)] {
            XCTAssertFalse(display.available(in: [main, display]))
        }
    }

    func testOtherActionsIgnoreStaleChoice() throws {
        for action: CaptureAction in [.captureArea, .captureWindow, .recordArea, .captureToolbar] {
            XCTAssertNil(try CaptureDisplay.target(action, from: panel, selected: external(), displays: []))
            let plan = CapturePlan(action, delay: 0, clipboard: false, origin: panel, display: external())
            XCTAssertNil(plan.display)
            let area = CGRect(x: 16, y: 32, width: 100, height: 80)
            let args = try plan.arguments(file: file, area: area)
            XCTAssertFalse(args.contains("-R-1920,-250,1920,1080"))
            if action == .recordArea { XCTAssertTrue(args.contains("-R16,32,100,80")) }
        }
    }
}
