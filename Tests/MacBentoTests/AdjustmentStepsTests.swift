/**
 * [INPUT]: 合成格数和按用例隔离的 UserDefaults 偏好域。
 * [OUTPUT]: 验证默认按键比例、嵌套上限、单项回退与读取时保留原始偏好。
 * [POS]: Shortcuts 的步长回归。不使用应用的默认偏好域，不注册按键或调节设备。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class AdjustmentStepsTests: XCTestCase {
    private func isolatedDefaults() throws -> UserDefaults {
        let suite = "MacBentoTests.AdjustmentSteps." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return defaults
    }

    func testDefaultsKeepOneSixteenthAndOneSixtyFourth() throws {
        let steps = AdjustmentSteps.load(try isolatedDefaults())
        XCTAssertEqual(steps, AdjustmentSteps(total: 64, standard: 4, fine: 1))
        XCTAssertEqual(steps.standardFraction, 0.0625)
        XCTAssertEqual(steps.fineFraction, 0.015625)
    }

    func testExtremeInputsRespectNestedBounds() {
        let low = AdjustmentSteps(total: .min, standard: .min, fine: .min)
        XCTAssertEqual(low.total, 2)
        XCTAssertEqual(low.standard, 1)
        XCTAssertEqual(low.fine, 1)
        let high = AdjustmentSteps(total: .max, standard: .max, fine: .max)
        XCTAssertEqual(high.total, 1024)
        XCTAssertEqual(high.standard, 1024)
        XCTAssertEqual(high.fine, 1024)
        XCTAssertEqual(high.standardFraction, 1)
        XCTAssertEqual(high.fineFraction, 1)
    }

    func testFineStepCannotExceedEffectiveStandardStep() {
        let steps = AdjustmentSteps(total: 75, standard: 6, fine: 10)
        XCTAssertEqual(steps.fine, 6)
        XCTAssertEqual(steps.standardFraction, 0.08, accuracy: 1e-12)
        XCTAssertEqual(steps.fineFraction, steps.standardFraction)
        XCTAssertEqual(AdjustmentSteps(total: 2), AdjustmentSteps(total: 2, standard: 2, fine: 1))
        XCTAssertEqual(AdjustmentSteps(total: 1024).fineFraction, 1.0 / 1024)
    }

    func testLoadingDoesNotOverwriteIndependentPreferences() throws {
        let defaults = try isolatedDefaults()
        defaults.set(8, forKey: AdjustmentSteps.totalKey)
        defaults.set(20, forKey: AdjustmentSteps.standardKey)
        defaults.set(12, forKey: AdjustmentSteps.fineKey)
        XCTAssertEqual(AdjustmentSteps.load(defaults), AdjustmentSteps(total: 8, standard: 8, fine: 8))
        defaults.removeObject(forKey: AdjustmentSteps.totalKey)
        XCTAssertEqual(AdjustmentSteps.load(defaults), AdjustmentSteps(total: 64, standard: 20, fine: 12))
        defaults.removeObject(forKey: AdjustmentSteps.standardKey)
        XCTAssertEqual(AdjustmentSteps.load(defaults), AdjustmentSteps(total: 64, standard: 4, fine: 4))
        XCTAssertEqual(defaults.integer(forKey: AdjustmentSteps.fineKey), 12)
    }

    func testMissingAndMalformedValuesStayIsolated() throws {
        let first = try isolatedDefaults()
        let second = try isolatedDefaults()
        first.set("无效", forKey: AdjustmentSteps.totalKey)
        first.set(0, forKey: AdjustmentSteps.standardKey)
        first.set(3, forKey: AdjustmentSteps.fineKey)
        XCTAssertEqual(AdjustmentSteps.load(first), AdjustmentSteps(total: 64, standard: 1, fine: 1))
        XCTAssertEqual(AdjustmentSteps.load(second), AdjustmentSteps())
        XCTAssertNil(second.object(forKey: AdjustmentSteps.totalKey))
    }
}
