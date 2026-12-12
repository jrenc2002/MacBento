/**
 * [INPUT]: 合成 14 档 HiDPI 桌面、越界尺寸和独立偏好域。
 * [OUTPUT]: 验证四个逻辑边界、越界当前项、单位方向、单步与连按、分屏保存和损坏配置。
 * [POS]: 用纯值桌面与按键模拟器覆盖显示器、快捷键和界面的共享契约。不访问真实屏幕。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class ScaleLimitsTests: XCTestCase {
    private func mode(_ i: Int) -> DisplayMode {
        let w = 1280 + i * 64, h = w * 9 / 16
        return DisplayMode(width: w, height: h, pixelWidth: w * 2, pixelHeight: h * 2, milliHz: 60_000)
    }

    private func panel(current: Int = 0) -> DisplayInfo {
        DisplayInfo(id: 1, uuid: "A", name: "示例", builtIn: false, primary: true,
                    current: mode(current), modes: (0..<14).map(mode))
    }

    func testLogicalDimensionsAreInclusiveAndCurrentOutsideBoundsIsRetained() {
        let range = ScaleLimits(minWidth: "1408", minHeight: "828", maxWidth: "1600", maxHeight: "954")
        for (current, expected) in [(0, [0, 3, 4, 5]), (4, [3, 4, 5]), (13, [3, 4, 5, 13])] {
            let display = panel(current: current)
            let plan = ScalePresentation(display, unit: .dimensions, limits: range)
            XCTAssertEqual(plan.modes, expected.map(mode))
            XCTAssertEqual(display.choices.count, 14)
            XCTAssertEqual(display.scaleSteps.count, 14)
        }
    }

    func testOneSidedLimitsAndNoAlternative() {
        let display = panel()
        func steps(_ value: ScaleLimits) -> [DisplayMode] {
            value.filtered(display.scaleSteps, current: display.current)
        }
        XCTAssertEqual(steps(.init(maxHeight: "756")), [mode(0), mode(1)])
        XCTAssertEqual(steps(.init(minWidth: "2112")), [mode(0), mode(13)])
        XCTAssertEqual(steps(.init(minHeight: "1800")), [mode(0)])
        XCTAssertEqual(steps(.init(maxWidth: "900", enabled: false)), display.scaleSteps)
    }

    func testMagnificationDoesNotFlipOrRescaleWhenCrossingAnEdge() {
        let limits = ScaleLimits(maxWidth: "1536")
        for i in [3, 12] {
            let full = ScalePresentation(panel(current: i), unit: .magnification)
            let scale = ScalePresentation(panel(current: i), unit: .magnification, limits: limits)
            XCTAssertEqual(scale.reference, full.reference)
            XCTAssertTrue(scale.reversed)
            XCTAssertEqual(scale.modes.last, mode(0))
            XCTAssertEqual(scale.percentage(mode(2)), full.percentage(mode(2)))
        }
    }

    func testInvalidAndBlankPreferencesNeverRestrict() throws {
        for limits in [ScaleLimits(minWidth: "0"), .init(maxHeight: "-1"), .init(minHeight: "1.5"),
                       .init(minWidth: "1920", maxWidth: "1920"), .init(minHeight: "1080", maxHeight: "720"),
                       .init(maxWidth: String(repeating: "9", count: 40))] {
            XCTAssertNotNil(limits.issue)
            XCTAssertNil(limits.encoded)
            XCTAssertEqual(ScaleLimits.decode(try JSONEncoder().encode(limits)), .init())
        }
        XCTAssertNil(ScaleLimits().encoded)
        XCTAssertEqual(ScaleLimits.decode(Data([0xff])), .init())
        let inactive = ScaleLimits(minWidth: "1550", enabled: false)
        XCTAssertEqual(ScaleLimits.decode(inactive.encoded), inactive)
    }

    func testSingleStepRespectsScreenPreferenceButDirectFavoriteDoesNot() throws {
        let suite = "MacBento.ScaleLimits." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let limits = ScaleLimits(minWidth: "1600")
        defaults.set(limits.encoded, forKey: ScaleLimits.key("A"))
        XCTAssertEqual(ScaleLimits.load("A", from: defaults), limits)
        XCTAssertEqual(ScaleLimits.load("B", from: defaults), .init())
        func result(_ action: ShortcutAction) -> DisplayMode? {
            let value = ScreenShortcut.resolve(action, screens: [panel()], pointer: 1,
                                               favorites: ["A": [mode(1).id]], defaults: defaults)
            guard case let .preview(_, mode) = value else { return nil }
            return mode
        }
        XCTAssertEqual(result(.moreSpace), mode(5))
        XCTAssertNil(result(.largerText))
        XCTAssertEqual(result(.nextFavorite), mode(1))
    }

    func testRepeatedKeyRequiresStillAvailableStepsOnRelease() throws {
        let limits = ScaleLimits(minWidth: "1600")
        var pick = try XCTUnwrap(ScalePick(panel(), unit: .desktop, limits: limits))
        XCTAssertTrue(pick.move(.scaleForward))
        XCTAssertEqual(pick.mode, mode(5))
        XCTAssertNotNil(pick.target(in: [panel()], unit: .desktop, limits: limits))
        XCTAssertNil(pick.target(in: [panel()], unit: .desktop, limits: .init(minWidth: "1700")))
    }
}
