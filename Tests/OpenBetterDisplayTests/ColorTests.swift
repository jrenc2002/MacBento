/**
 * [INPUT]: 使用合成校色曲线与 ColorSync 配置字典。
 * [OUTPUT]: 验证调光边界、三通道调节和配置还原语义。
 * [POS]: Color 的纯运算回归测试，避免写入开发者的显示设备。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import OpenBetterDisplay

final class ColorTests: XCTestCase {
    private let original = ToneCurve(red: [0, 0.2, 1], green: [0, 0.4, 1], blue: [0, 0.6, 1])

    func testDimmingRetainsVisibleDesktop() {
        XCTAssertEqual(ColorController.shadeOpacity(-1), 0.9)
        XCTAssertEqual(ColorController.shadeOpacity(0), 0.9)
        XCTAssertEqual(ColorController.shadeOpacity(0.5), 0.45)
        XCTAssertEqual(ColorController.shadeOpacity(1), 0)
        XCTAssertEqual(ColorController.shadeOpacity(2), 0)
        XCTAssertEqual(ColorController.shadeOpacity(.nan), 0)
    }

    func testNeutralCurvePreservesCalibration() {
        XCTAssertEqual(original.applying(ToneSettings()), original)
        let warm = original.applying(ToneSettings(temperature: 1))
        let cool = original.applying(ToneSettings(temperature: -1))
        XCTAssertEqual(warm.red, original.red)
        XCTAssertLessThan(warm.blue[1], original.blue[1])
        XCTAssertLessThan(cool.red[1], original.red[1])
        XCTAssertEqual(cool.blue, original.blue)
    }

    func testCurveAdjustsMidtonesAndClampsHighlights() {
        let adjusted = original.applying(ToneSettings(contrast: 1.6, gamma: 2, green: 1.5))
        XCTAssertTrue(adjusted.isUsable)
        XCTAssertEqual(adjusted.blue.first, 0)
        XCTAssertEqual(adjusted.green.last, 1)
        XCTAssertGreaterThan(adjusted.green[1], original.green[1])
    }

    func testRejectsBlackAndMalformedCurves() {
        XCTAssertFalse(ToneCurve(red: [0, 0], green: [0, 0], blue: [0, 0]).isUsable)
        XCTAssertFalse(ToneCurve(red: [0, 1], green: [0], blue: [0, 1]).isUsable)
        XCTAssertFalse(ToneCurve(red: [0, 1], green: [.nan, 1], blue: [0, 1]).isUsable)
    }

    func testFactoryProfileAndOverridesRemainDistinct() {
        let file = URL(fileURLWithPath: "/Profiles/Example.icc")
        let factory: [String: Any] = ["default": "42", "42": [:], "43": [:]]
        func resolve(_ custom: [String: Any]) -> ProfileSelection? {
            ProfileSelection.selection(factory: factory, custom: custom, defaultKey: "default")
        }
        XCTAssertEqual(resolve(["42": file]), .custom(file))
        XCTAssertEqual(resolve(["43": file]), .factory)
        XCTAssertEqual(resolve(["42": NSNull()]), .factory)
        XCTAssertNil(resolve(["42": 42]))
        XCTAssertNil(ProfileSelection.selection(factory: ["1": [:], "2": [:]], custom: [:], defaultKey: "default"))
    }
}
