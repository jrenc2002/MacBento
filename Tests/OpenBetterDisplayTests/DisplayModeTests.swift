/**
 * [INPUT]: 模拟同尺寸的标准、HiDPI 和不同刷新率模式。
 * [OUTPUT]: 检查缩放列表去重、默认刷新率及当前模式保留。
 * [POS]: 保护菜单、主窗口与快捷键共用的模式规则。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import OpenBetterDisplay

final class DisplayModeTests: XCTestCase {
    func mode(_ width: Int, _ scale: Int, _ rate: Int) -> DisplayMode {
        DisplayMode(width: width, height: 800, pixelWidth: width * scale,
                    pixelHeight: 800 * scale, milliHz: rate)
    }

    func testScaleStepsStayOnSameAspectAndDensity() {
        let current = mode(1280, 2, 60_000)
        XCTAssertFalse(mode(1280, 1, 60_000).isScaleStep(from: current))
        XCTAssertFalse(mode(1600, 2, 60_000).isScaleStep(from: current))
        let smaller = DisplayMode(width: 1025, height: 640, pixelWidth: 2050, pixelHeight: 1280, milliHz: 60_000)
        XCTAssertTrue(smaller.isScaleStep(from: current))
    }

    func testKeepRetinaAndStandardSeparate() {
        let normal = mode(1280, 1, 60_000)
        let retina = mode(1280, 2, 60_000)
        XCTAssertEqual(DisplayMode.choices([normal, normal, retina], near: normal), [retina, normal])
        XCTAssertNotEqual(retina.id, normal.id)
    }

    func testKeepNearestRateAndMissingCurrent() {
        let current = mode(1600, 2, 59_940)
        let closest = mode(1920, 2, 60_000)
        XCTAssertEqual(DisplayMode.choices([mode(1920, 2, 120_000), closest], near: current), [current, closest])
        XCTAssertEqual(mode(1280, 2, 0).rate, "自动")
    }
}
