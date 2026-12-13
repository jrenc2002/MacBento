/**
 * [INPUT]: 模拟系统档位、已签注的覆盖文件、准确的面板宽度和搜索词。
 * [OUTPUT]: 验证按放大率查找、横竖屏密度配对、收藏交集和无可用配置时的空结果。
 * [POS]: 仅测试模式浏览器的只读筛选，不写文件、读取实际设备或发起试用。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class ConfiguredModeTests: XCTestCase {
    let model = DisplayOverride(vendor: 0x610, product: 0x34)
    let native = DisplayOverride.Size(width: 3840, height: 2160)!

    func mode(_ width: Int, _ density: Int, _ rate: Int, rotated: Bool = false) -> DisplayMode {
        let height = Int((Double(width) * 9 / 16).rounded())
        let (w,h) = rotated ? (height, width) : (width, height)
        return DisplayMode(width: w, height: h, pixelWidth: w * density, pixelHeight: h * density, milliHz: rate)
    }

    func testMagnificationTokensMatchWholeOrDecimalValuesAndOtherTerms() {
        let a = mode(3072, 2, 60000), b = mode(3072, 1, 60000), c = mode(2560, 2, 60000)
        let d = mode(3060, 2, 60000)
        let all = [a,b,c,d]
        var filter = ModeFilter()
        func matches(_ text: String, reference: Int? = 3840) -> [DisplayMode] {
            filter.query = text
            return filter.results(in: all, favorites: [], nativeWidth: reference)
        }
        XCTAssertEqual(matches("125% HiDPI"), [a, d])
        XCTAssertEqual(matches("125.0％"), [a, b])
        XCTAssertEqual(matches("125.5%"), [d])
        XCTAssertEqual(matches("150% 2560×1440"), [c])
        XCTAssertTrue(matches("25%").isEmpty)
        XCTAssertTrue(matches("125%", reference: nil).isEmpty)
        XCTAssertTrue(matches("125%", reference: 0).isEmpty)
        XCTAssertEqual(matches("3072x1728", reference: nil), [a,b])
    }

    func testOnlyVerifiedDensityAndSizePassAtAnyRefreshRate() throws {
        for rotated in [false, true] {
            let a = mode(3072, 2, 60000, rotated: rotated)
            let b = mode(3072, 2, 120000, rotated: rotated)
            let low = mode(3072, 1, 60000, rotated: rotated)
            let wrong = mode(3072, 3, 60000, rotated: rotated)
            let extra = mode(1920, 2, 60000, rotated: rotated)
            let all = [a, b, low, wrong, extra]
            var plan = ScalingPlan()
            plan.custom = [.init(width: "3072", height: "1728"), .init(width: "3840", height: "2160")]
            plan.includeStandard = false
            let xml = try plan.prepare(for: model, native: native)
            let state = try ScalingInstallation(model: model).state(for: xml)
            let audit = try XCTUnwrap(ScalingAudit(model: model, state: state, modes: all, rotated: rotated))
            var filter = ModeFilter()
            filter.configured = audit.matchingModes(in: all, rotated: rotated)
            XCTAssertEqual(filter.results(in: all, favorites: []), [a,b])
            filter.favoritesOnly = true
            XCTAssertEqual(filter.results(in: all, favorites: [a.id, low.id, extra.id]), [a])
            filter.milliHz = 120000
            XCTAssertTrue(filter.results(in: all, favorites: [a.id]).isEmpty)
        }
    }

    func testNoMatchingConfigurationNeverFallsBackToAllModes() {
        let modes = [mode(1920, 2, 60000)]
        var filter = ModeFilter()
        filter.configured = []
        XCTAssertTrue(filter.results(in: modes, favorites: []).isEmpty)
        filter.configured = nil
        XCTAssertEqual(filter.results(in: modes, favorites: []), modes)
    }
}
