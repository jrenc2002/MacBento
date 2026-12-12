/**
 * [INPUT]: 使用模拟的横竖屏模式、渲染尺寸、刷新率及收藏标识。
 * [OUTPUT]: 验证缩放去重、默认刷新率、当前模式保留与浏览器的组合筛选。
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

    func testBrowserSearchesDesktopAndRenderedPixelsWithoutMergingRates() {
        let desktop = mode(1280, 1, 60_000)
        let retina = mode(1280, 2, 59_940)
        let otherRate = mode(1280, 2, 60_000)
        let modes = [desktop, retina, otherRate]
        for query in ["2560x1600", "2560 × 1600", "2560*1600", "1280X800 HiDPI"] {
            XCTAssertEqual(ModeFilter(query: query).results(in: modes, favorites: []), [retina, otherRate])
        }
        XCTAssertEqual(ModeFilter(query: "1280 800").results(in: modes, favorites: []), modes)
        XCTAssertEqual(ModeFilter(density: .low).results(in: modes, favorites: []), [desktop])
    }

    func testBrowserCombinesFiltersAndKeepsPreciseRateAndFavoriteIdentity() {
        let selected = mode(1280, 2, 59_940)
        let unstarred = DisplayMode(width: 1440, height: 900, pixelWidth: 2880, pixelHeight: 1800, milliHz: 59_940)
        let others = [mode(1280, 1, 59_940), mode(1280, 2, 60_000), mode(1600, 2, 59_940)]
        let modes = others + [selected, unstarred]
        let filter = ModeFilter(density: .high, aspect: "16:10", milliHz: 59_940, favoritesOnly: true)
        XCTAssertEqual(filter.results(in: modes, favorites: Set((others + [selected]).map(\.id))), [selected])
        XCTAssertTrue(filter.results(in: modes, favorites: ["stale"]).isEmpty)
        XCTAssertEqual(ModeFilter().results(in: modes, favorites: []), modes)
    }

    func testBrowserKeepsAutomaticRateAndRoundedOrPortraitRatios() {
        func ratio(_ w: Int, _ h: Int) -> String {
            ModeFilter.ratio(DisplayMode(width: w, height: h, pixelWidth: w, pixelHeight: h, milliHz: 0))
        }
        XCTAssertEqual(ratio(1366, 768), "16:9")
        XCTAssertEqual(ratio(1080, 1920), "9:16")
        XCTAssertEqual(ratio(1710, 1068), "16:10")
        XCTAssertNotEqual(ratio(1710, 1107), "16:10")
        XCTAssertEqual(ratio(1024, 1024), "1:1")
        XCTAssertEqual(ratio(0, 0), "未知")
        let automatic = mode(1280, 2, 0)
        let modes = [mode(1280, 2, 60_000), automatic]
        XCTAssertEqual(ModeFilter(milliHz: 0).results(in: modes, favorites: []), [automatic])
    }
}
