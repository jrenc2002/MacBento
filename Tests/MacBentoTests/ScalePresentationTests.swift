/**
 * [INPUT]: 合成带有原生和默认标志的桌面、重复刷新率和隔离的偏好域。
 * [OUTPUT]: 验证两类百分比、方向、档位门槛、基准冲突与按屏保存。
 * [POS]: Displays 的离线计算回归。只比较已有模式，不切换屏幕。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import IOKit.graphics
import XCTest
@testable import MacBento

final class ScalePresentationTests: XCTestCase {
    private func mode(_ width: Int, rate: Int = 60_000) -> DisplayMode {
        .init(width: width, height: width * 9 / 16, pixelWidth: width * 2,
              pixelHeight: width * 9 / 8, milliHz: rate)
    }

    private func display(count: Int = 12, reference: ScaleReference? = nil) -> DisplayInfo {
        let modes = (0..<count).map { mode(1280 + 64 * $0) }
        return DisplayInfo(id: 1, uuid: "fixture", name: "Test", builtIn: false, primary: true,
                           current: mode(1280), modes: modes + [mode(1280, rate: 50_000)], scaleReference: reference)
    }

    func testMagnificationUsesNativePixelsAndReversesOnlyTheSlider() {
        var basis = ScaleReference()
        basis.record(mode(1920), flags: UInt32(kDisplayModeNativeFlag))
        basis.record(mode(1920, rate: 120_000), flags: UInt32(kDisplayModeNativeFlag))
        let screen = display(reference: basis)
        let scale = ScalePresentation(screen, unit: .magnification)
        XCTAssertTrue(scale.showsPercentage)
        XCTAssertFalse(scale.estimated)
        XCTAssertEqual(scale.fraction(screen.current), 3)
        XCTAssertEqual(scale.fraction(mode(1920)), 2)
        XCTAssertEqual(scale.modes, Array(screen.scaleSteps.reversed()))
        XCTAssertEqual(scale.modes.last, screen.current)
        XCTAssertTrue(scale.label(screen.current).contains(screen.current.size))
        XCTAssertEqual(scale.trailing, "文字更大")
    }

    func testDesktopUsesDefaultLogicalWidthWithoutReversing() {
        var basis = ScaleReference()
        basis.record(mode(1600), flags: UInt32(kDisplayModeDefaultFlag))
        let screen = display(reference: basis)
        let scale = ScalePresentation(screen, unit: .desktop)
        XCTAssertEqual(scale.fraction(screen.current), 0.8)
        XCTAssertEqual(scale.fraction(mode(1600)), 1)
        XCTAssertFalse(scale.estimated)
        XCTAssertEqual(scale.modes, screen.scaleSteps)
        XCTAssertEqual(scale.leading, "文字更大")
        let plain = ScalePresentation(screen, unit: .dimensions)
        XCTAssertNil(plain.fraction(screen.current))
        XCTAssertEqual(plain.label(screen.current), screen.current.size)
    }

    func testElevenStepsAndDuplicateRefreshRateKeepNormalDirection() {
        let screen = display(count: 11)
        let scale = ScalePresentation(screen, unit: .magnification)
        XCTAssertEqual(scale.modes.count, 11)
        XCTAssertFalse(scale.showsPercentage)
        XCTAssertTrue(scale.estimated)
        XCTAssertEqual(scale.modes, screen.scaleSteps)
        XCTAssertEqual(scale.label(screen.current), screen.current.size)
        XCTAssertNotNil(scale.percentage(screen.current))
    }

    func testAmbiguousFlagsAlwaysShowEstimate() {
        var basis = ScaleReference()
        for width in [1920, 1440, 1920] {
            basis.record(mode(width), flags: UInt32(kDisplayModeNativeFlag | kDisplayModeDefaultFlag))
        }
        let screen = display(reference: basis)
        for unit in [ScaleUnit.desktop, .magnification] {
            let scale = ScalePresentation(screen, unit: unit)
            XCTAssertTrue(scale.estimated)
            XCTAssertTrue(scale.label(screen.current).hasPrefix("≈"))
        }
    }

    func testUnitPreferenceIsPerDisplayAndDefaultsToDimensions() throws {
        let suite = "MacBento.Scale." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(ScaleUnit.magnification.rawValue, forKey: ScaleUnit.key("A"))
        defaults.set("invalid", forKey: ScaleUnit.key("B"))
        XCTAssertEqual(ScaleUnit.load("A", from: defaults), .magnification)
        XCTAssertEqual(ScaleUnit.load("B", from: defaults), .dimensions)
        XCTAssertEqual(ScaleUnit.load("C", from: defaults), .dimensions)
    }
}
