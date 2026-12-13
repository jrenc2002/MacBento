/**
 * [INPUT]: 模拟内屏两组可用区域、横竖屏缩放方案、刷新率与收藏标识。
 * [OUTPUT]: 验证每档取整后的双向可达性、缩放去重、当前模式保留与浏览器筛选。
 * [POS]: 保护菜单、主窗口与快捷键共用的模式规则。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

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

    func testEveryGeneratedSizeCanReachAllPeersDespiteRounding() throws {
        var plan = ScalingPlan()
        plan.flexible = true
        let model = DisplayOverride(vendor: 1, product: 2)
        for (width, height) in [(3440, 1440), (3024, 1964)] {
            let result = try plan.prepare(for: model, native: .init(width: width, height: height))
            for rotate in [false, true] {
                let modes = result.sizes.map { size in
                    let (w, h) = rotate ? (size.height, size.width) : (size.width, size.height)
                    return DisplayMode(width: w, height: h, pixelWidth: w * 2, pixelHeight: h * 2, milliHz: 60_000)
                }
                let worst = modes.map { origin in modes.filter { $0.isScaleStep(from: origin) }.count }.min()
                XCTAssertEqual(worst, modes.count, "\(width) × \(height) · 旋转 \(rotate)")
            }
        }
    }

    func testMacBookStepsRetainCameraAreaInBothDirections() {
        func retina(_ width: Int, _ height: Int) -> DisplayMode {
            DisplayMode(width: width, height: height, pixelWidth: 2 * width, pixelHeight: 2 * height, milliHz: 60_000)
        }
        let full = [retina(1024, 663), retina(1280, 828), retina(1440, 932), retina(1710, 1107), retina(1920, 1243)]
        let below = [retina(1024, 640), retina(1280, 800), retina(1440, 900), retina(1710, 1068), retina(1920, 1200)]
        for family in [full, below] {
            for current in family {
                let panel = DisplayInfo(id: 1, uuid: "test", name: "test", builtIn: true, primary: true,
                                        current: current, modes: full + below)
                XCTAssertEqual(panel.scaleSteps.map(\.size), family.map(\.size))
            }
        }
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
        let filter = ModeFilter(density: .high, aspects: ["16:10"], rates: [59_940], favoritesOnly: true)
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
        XCTAssertEqual(ModeFilter(rates: [0]).results(in: modes, favorites: []), [automatic])
    }
}
