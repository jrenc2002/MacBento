/**
 * [INPUT]: 八位 sRGB 样本、灰阶拐点、WCAG 2.2 四项门槛及其相邻浮点值。
 * [OUTPUT]: 验证相对亮度、两色交换、输入目标隔离和临界比值判定。
 * [POS]: Pixel 的纯值测试。独立于系统取色、最近记录和桌面环境。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class ContrastTests: XCTestCase {
    func testLinearizationBoundaryAndPrimaryWeights() throws {
        let samples = [
            ("#0A0A0A", 0.003035269835488375), ("#0B0B0B", 0.003346535763899161),
            ("#F00", 0.2126), ("#0F0", 0.7152), ("#00F", 0.0722)
        ]
        for (hex, luminance) in samples {
            XCTAssertEqual(try XCTUnwrap(PixelColor(hex)).relativeLuminance, luminance, accuracy: 1e-14)
        }
    }

    func testIndependentTargetsAndSymmetry() throws {
        let first = try XCTUnwrap(PixelColor("#AB2"))
        let second = try XCTUnwrap(PixelColor("#245"))
        var contrast = PixelContrast()
        XCTAssertEqual(contrast.ratio, 21, accuracy: 1e-12)
        contrast.select(first)
        XCTAssertEqual(contrast.foreground, first)
        XCTAssertEqual(contrast.background.hex, "#FFFFFF")
        contrast.target = .background
        contrast.select(first)
        XCTAssertEqual(contrast.ratio, 1)
        contrast.select(second)
        let original = contrast.ratio
        contrast.swapColors()
        XCTAssertEqual(contrast.ratio, original)
        XCTAssertEqual(contrast.foreground, second)
        XCTAssertEqual(contrast.background, first)
        XCTAssertEqual(contrast.target, .background)
    }

    func testSeedsFromTheTwoMostRecentColors() throws {
        let colors = try ["#777", "#FFF", "#000"].map { try XCTUnwrap(PixelColor($0)) }
        let contrast = PixelContrast(recent: colors)
        XCTAssertEqual(contrast.foreground, colors[0])
        XCTAssertEqual(contrast.background, colors[1])
        XCTAssertEqual(contrast.ratio, 4.478089453577214, accuracy: 1e-12)
        XCTAssertFalse(TextContrastRule.regularAA.passes(contrast.ratio))
        XCTAssertTrue(TextContrastRule.largeAA.passes(contrast.ratio))
    }

    func testMinimumIsInclusiveWithoutRounding() {
        let thresholds: [(TextContrastRule, Double)] = [
            (.regularAA, 4.5), (.regularAAA, 7), (.largeAA, 3), (.largeAAA, 4.5)
        ]
        for (rule, limit) in thresholds {
            XCTAssertFalse(rule.passes(limit.nextDown))
            XCTAssertTrue(rule.passes(limit))
            XCTAssertTrue(rule.passes(limit.nextUp))
        }
    }

    func testColorsJustBelowAndAboveEachThresholdAgainstWhite() throws {
        let pairs: [(TextContrastRule, String, String)] = [
            (.largeAA, "#B178FF", "#CA8722"),
            (.regularAA, "#A76744", "#B15C77"),
            (.largeAAA, "#A76744", "#B15C77"),
            (.regularAAA, "#8C03CC", "#294CCC")
        ]
        for (rule, below, above) in pairs {
            let low = PixelContrast(recent: [try XCTUnwrap(PixelColor(below))]).ratio
            let high = PixelContrast(recent: [try XCTUnwrap(PixelColor(above))]).ratio
            XCTAssertEqual(low, rule.minimum, accuracy: 0.0001)
            XCTAssertEqual(high, rule.minimum, accuracy: 0.0001)
            XCTAssertFalse(rule.passes(low))
            XCTAssertTrue(rule.passes(high))
        }
    }
}
