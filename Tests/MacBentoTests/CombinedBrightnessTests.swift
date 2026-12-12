/**
 * [INPUT]: 模拟两类设备、手动读数和有限档位的背光。组合位置取自固定网格和切换边界。
 * [OUTPUT]: 核对默认值、分段连续性、单调往返、硬件半档误差及非法输入拒绝。
 * [POS]: Hardware 离线回归。只调用 CombinedBrightness，不读取或写入任何设备。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class CombinedBrightnessTests: XCTestCase {
    func testDefaultsKeepAppleAndExternalRangesSeparate() throws {
        let apple = CombinedBrightness(apple: true)
        let external = CombinedBrightness(apple: false)
        XCTAssertEqual(apple, CombinedBrightness(switchover: 0.25, minimum: 0))
        XCTAssertEqual(external, CombinedBrightness(switchover: 0.5, minimum: 0))
        XCTAssertEqual(try XCTUnwrap(apple.levels(at: 0.125)).software, 0.5)
        XCTAssertEqual(try XCTUnwrap(external.levels(at: 0.125)).software, 0.25)
        XCTAssertEqual(try XCTUnwrap(apple.levels(at: 0.625)).hardware, 0.5)
        XCTAssertEqual(try XCTUnwrap(external.levels(at: 0.625)).hardware, 0.25)
    }

    func testCustomFloorAndFractionalSwitchoverMeetAtFullSoftwareBrightness() throws {
        let map = CombinedBrightness(switchover: 0.0625, minimum: 0.2)
        let darkest = try XCTUnwrap(map.levels(at: 0))
        XCTAssertEqual(darkest.hardware, 0.2)
        XCTAssertEqual(darkest.software, 0)
        let middle = try XCTUnwrap(map.levels(at: map.switchover))
        XCTAssertEqual(middle.hardware, 0.2)
        XCTAssertEqual(middle.software, 1)
        let high = try XCTUnwrap(map.levels(at: 0.53125))
        XCTAssertEqual(high.hardware, 0.6, accuracy: 1e-12)
        XCTAssertEqual(high.software, 1)
        let brightest = try XCTUnwrap(map.levels(at: 1))
        XCTAssertEqual(brightest.hardware, 1)
        XCTAssertEqual(brightest.software, 1)
        let data = try JSONEncoder().encode(map)
        XCTAssertEqual(try JSONDecoder().decode(CombinedBrightness.self, from: data), map)
    }

    func testMonotoneAndReversibleThroughBothRanges() throws {
        for point in [0.01, 0.125, 0.25, 0.5, 0.99] {
            for floor in [0.0, 0.096, 0.99] {
                let map = CombinedBrightness(switchover: point, minimum: floor)
                var previous = try XCTUnwrap(map.levels(at: 0))
                for step in 0...1000 {
                    let position = Double(step) / 1000
                    let pair = try XCTUnwrap(map.levels(at: position))
                    XCTAssertGreaterThanOrEqual(pair.hardware, previous.hardware)
                    XCTAssertGreaterThanOrEqual(pair.software, previous.software)
                    XCTAssertTrue(pair.hardware == floor || pair.software == 1)
                    let restored = try XCTUnwrap(map.position(hardware: pair.hardware, software: pair.software))
                    XCTAssertEqual(restored, position, accuracy: 1e-12)
                    previous = pair
                }
            }
        }
    }

    func testReadbackToleratesHardwareQuantizationOnly() throws {
        let map = CombinedBrightness(switchover: 0.5, minimum: 0.125)
        for rounded in [0.12, 0.13] {
            XCTAssertEqual(map.position(hardware: rounded, software: 0.5), 0.25)
            XCTAssertNil(map.position(hardware: rounded, software: 0.5, tolerance: 0))
        }
        XCTAssertEqual(map.position(hardware: 0.12, software: 1), 0.5)
        let halfStep = 0.5 / 20
        XCTAssertEqual(map.position(hardware: 0.15, software: 0.5, tolerance: halfStep), 0.25)
        XCTAssertNil(map.position(hardware: 0.15, software: 0.5))
        XCTAssertNil(map.position(hardware: 0.119, software: 1))
        XCTAssertNil(map.position(hardware: 0.8, software: 0.999))
        XCTAssertNil(map.position(hardware: 1, software: 0))
        let precise = try XCTUnwrap(map.position(hardware: 0.126, software: 1))
        XCTAssertGreaterThan(precise, map.switchover)
    }

    func testInvalidRequestsAndManualReadingsHaveNoTarget() {
        let map = CombinedBrightness(apple: false)
        for bad in [Double.nan, .infinity, -.infinity, -0.001, 1.001] {
            XCTAssertNil(map.levels(at: bad))
            XCTAssertNil(map.position(hardware: bad, software: 1))
            XCTAssertNil(map.position(hardware: 0, software: bad))
            XCTAssertNil(map.position(hardware: 0, software: 1, tolerance: bad))
        }
        XCTAssertNil(map.position(hardware: 0, software: 1, tolerance: 0.51))
    }

    func testInvalidConfigurationCannotGenerateWritesOrClaimReadback() {
        for bad in [Double.nan, .infinity, -.infinity, -0.01, 0.991, 1] {
            for map in [CombinedBrightness(switchover: bad), CombinedBrightness(switchover: 0.5, minimum: bad)] {
                XCTAssertFalse(map.isValid)
                XCTAssertNil(map.levels(at: 0.5))
                XCTAssertNil(map.position(hardware: 0.5, software: 1))
            }
        }
        XCTAssertNil(CombinedBrightness(switchover: 0).levels(at: 0))
        XCTAssertNil(CombinedBrightness(switchover: 0.0099).levels(at: 0.5))
    }
}
