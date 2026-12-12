/**
 * [INPUT]: 合成的滑块位置、硬件与软件读数、异常配置和量化误差。
 * [OUTPUT]: 验证切换边界、单调性、振幅曲线、双向换算及手动组合识别。
 * [POS]: Audio 纯计算测试。无需声音设备，不调整系统音量。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class VolumeMappingTests: XCTestCase {
    func testDefaultFloorSilenceAndSwitchover() {
        let map = VolumeMapping()
        XCTAssertEqual(map.levels(at: 0).hardware, 0.05)
        XCTAssertEqual(map.levels(at: 0).software, 0)
        XCTAssertEqual(map.levels(at: 0.1).software, 0.5)
        XCTAssertEqual(map.levels(at: 0.2).hardware, 0.05)
        XCTAssertEqual(map.levels(at: 0.2).software, 1)
        XCTAssertEqual(map.levels(at: 0.6).hardware, 0.525, accuracy: 1e-12)
        XCTAssertEqual(map.levels(at: 0.6).software, 1)
        XCTAssertEqual(map.levels(at: 1).hardware, 1)
    }

    func testOverlapMovesBothControlsWithinTheCenteredInterval() {
        let map = VolumeMapping(minimum: 0.1, maximum: 0.8, switchover: 0.4, overlap: 0.2)
        XCTAssertEqual(map.levels(at: 0.3).hardware, 0.1, accuracy: 1e-12)
        XCTAssertEqual(map.levels(at: 0.3).software, 0.6, accuracy: 1e-12)
        XCTAssertEqual(map.levels(at: 0.4).hardware, 0.2, accuracy: 1e-12)
        XCTAssertEqual(map.levels(at: 0.4).software, 0.8, accuracy: 1e-12)
        XCTAssertEqual(map.levels(at: 0.5).hardware, 0.3, accuracy: 1e-12)
        XCTAssertEqual(map.levels(at: 0.5).software, 1)
        XCTAssertEqual(map.levels(at: 1).hardware, 0.8, accuracy: 1e-12)
    }

    func testGainAppliesCurveOnlyToAmplitude() {
        for (curve, exponent) in [(-2.0, 1.0), (1, 1), (2, 2), (3.5, 3.5), (9, 5)] {
            let map = VolumeMapping(curve: curve)
            let logical = map.levels(at: 0.1).software
            XCTAssertEqual(logical, 0.5)
            XCTAssertEqual(map.gain(at: logical), pow(0.5, exponent), accuracy: 1e-12)
            XCTAssertEqual(map.gain(at: -1), 0)
            XCTAssertEqual(map.gain(at: 2), 1)
        }
    }

    func testMonotoneAndReversibleAcrossClippedOverlaps() throws {
        for point in [0.01, 0.2, 0.5, 0.99] {
            for overlap in [0, 0.1, 0.98] {
                let map = VolumeMapping(minimum: 0.08, maximum: 0.93, switchover: point, overlap: overlap)
                var previous = map.levels(at: 0)
                for step in 0...200 {
                    let position = Double(step) / 200
                    let pair = map.levels(at: position)
                    XCTAssertGreaterThanOrEqual(pair.hardware, previous.hardware)
                    XCTAssertGreaterThanOrEqual(pair.software, previous.software)
                    let restored = try XCTUnwrap(map.position(hardware: pair.hardware,
                                                              software: pair.software, tolerance: 0))
                    XCTAssertEqual(restored, position, accuracy: 1e-12)
                    previous = pair
                }
            }
        }
    }

    func testManualValuesAndQuantizedReadback() throws {
        let map = VolumeMapping(switchover: 0.4, overlap: 0.2)
        XCTAssertEqual(map.position(hardware: 0.054, software: 0), 0)
        XCTAssertEqual(map.position(hardware: 0.054, software: 0.5), 0.25)
        let pair = map.levels(at: 0.41)
        let rounded = (pair.hardware * 100).rounded() / 100
        let restored = try XCTUnwrap(map.position(hardware: rounded, software: pair.software))
        XCTAssertEqual(restored, 0.41, accuracy: 0.005)
        XCTAssertNil(map.position(hardware: rounded, software: pair.software, tolerance: 0))
        XCTAssertNil(map.position(hardware: 0.04, software: 0.2))
        XCTAssertNil(map.position(hardware: 0.95, software: 0.4))
        XCTAssertNil(map.position(hardware: 0.05, software: 1))
    }

    func testRangeAndInvalidReadback() {
        let map = VolumeMapping(minimum: -1, maximum: 2, switchover: -1, overlap: -1)
        XCTAssertEqual(map.levels(at: -1).hardware, 0)
        XCTAssertEqual(map.levels(at: 0.005).software, 0.5)
        XCTAssertEqual(map.levels(at: 2).hardware, 1)
        XCTAssertEqual(VolumeMapping(switchover: 3).levels(at: 0.495).software, 0.5)
        XCTAssertEqual(VolumeMapping(switchover: 0.5, overlap: 2).levels(at: 0.495).software, 0.5)
        for invalid in [Double.nan, .infinity, -.infinity, -0.01, 1.01] {
            XCTAssertNil(map.position(hardware: invalid, software: 0.5))
            XCTAssertNil(map.position(hardware: 0.5, software: invalid))
        }
        for invalid in [Double.nan, .infinity, -.infinity, -1] {
            XCTAssertNil(map.position(hardware: 0, software: 0, tolerance: invalid))
        }
    }

    func testNonFiniteWritesAreSilentAndCorruptSettingsStayBounded() {
        for value in [Double.nan, .infinity, -.infinity] {
            XCTAssertEqual(VolumeMapping().levels(at: value).software, 0)
            XCTAssertEqual(VolumeMapping().gain(at: value), 0)
            let map = VolumeMapping(minimum: value, maximum: value, switchover: value, overlap: value, curve: value)
            XCTAssertEqual(map.levels(at: 1).hardware, 0)
            XCTAssertEqual(map.levels(at: 0.1).software, 0.5)
            XCTAssertEqual(map.gain(at: 0.5), 0.25)
        }
    }

    func testFixedHardwareLevelNeverExceedsMaximum() throws {
        let map = VolumeMapping(minimum: 0.8, maximum: 0.3)
        XCTAssertEqual(map.levels(at: 0).hardware, 0.3)
        XCTAssertEqual(map.levels(at: 1).hardware, 0.3)
        XCTAssertEqual(try XCTUnwrap(map.position(hardware: 0.3, software: 0.5)), 0.1, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(map.position(hardware: 0.3, software: 1)), 0.2, accuracy: 1e-12)
        XCTAssertNil(map.position(hardware: 0.8, software: 1))
        XCTAssertEqual(try JSONDecoder().decode(VolumeMapping.self, from: JSONEncoder().encode(map)), map)
    }
}
