/**
 * [INPUT]: 合成两代电池驱动字段、供电状态和适配器功率。不调用 IOKit 设备接口。
 * [OUTPUT]: 验证容量来源、比例、带符号电流、功率方向与数据冲突下的缺测状态。
 * [POS]: Power 详情解码测试。与系统电量测试分离，防止把百分数当成毫安时。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class PowerDetailTests: XCTestCase {
    func testTopLevelCapacityIgnoresDisplayedPercentageAndNominalCapacity() throws {
        let detail = BatteryDetail(status: .battery, properties: [
            "CurrentCapacity": 55, "MaxCapacity": 100, "NominalChargeCapacity": 5_200,
            "AppleRawCurrentCapacity": 2_500, "AppleRawMaxCapacity": 4_800, "DesignCapacity": 6_000,
            "CycleCount": 107
        ])
        XCTAssertEqual(detail.remainingMAh, 2_500)
        XCTAssertEqual(detail.fullMAh, 4_800)
        XCTAssertEqual(detail.designMAh, 6_000)
        XCTAssertEqual(try XCTUnwrap(detail.designRatio), 0.8, accuracy: 0.0001)
        XCTAssertEqual(detail.cycles, 107)
    }

    func testNestedCapacityKeepsRatioAboveDesignValue() throws {
        let detail = BatteryDetail(status: .charging, properties: [
            "BatteryData": ["RemainingCapacity": 1_500, "FullChargeCapacity": 4_040,
                            "DesignCapacity": 4_000, "NominalChargeCapacity": 4_200]
        ])
        XCTAssertEqual(detail.remainingMAh, 1_500)
        XCTAssertEqual(detail.fullMAh, 4_040)
        XCTAssertEqual(try XCTUnwrap(detail.designRatio), 1.01, accuracy: 0.0001)
    }

    func testMissingFieldsDoNotProduceSyntheticHealthOrCurrent() {
        let detail = BatteryDetail(status: .battery, properties: [
            "CurrentCapacity": 51, "MaxCapacity": 100,
            "BatteryData": ["NominalChargeCapacity": 4_200, "DesignCapacity": 5_000]
        ])
        XCTAssertNil(detail.remainingMAh)
        XCTAssertNil(detail.fullMAh)
        XCTAssertNil(detail.designRatio)
        XCTAssertNil(detail.milliamps)
        XCTAssertNil(detail.estimatedWatts)
        XCTAssertNil(detail.adapterWatts)
    }

    func testRejectsWrongTypesAndInvalidCapacitiesWhileRetainingZero() {
        let detail = BatteryDetail(status: .battery, properties: [
            "CycleCount": 0, "Voltage": true, "Amperage": 1.25, "DesignCapacity": 0,
            "AppleRawCurrentCapacity": 0, "AppleRawMaxCapacity": 65_535,
            "BatteryData": ["FullChargeCapacity": 4_000]
        ], adapter: "140")
        XCTAssertEqual(detail.cycles, 0)
        XCTAssertEqual(detail.remainingMAh, 0)
        XCTAssertEqual(detail.fullMAh, 4_000)
        XCTAssertNil(detail.millivolts)
        XCTAssertNil(detail.milliamps)
        XCTAssertNil(detail.adapterWatts)
        XCTAssertNil(detail.designRatio)
    }

    func testDischargingAcceptsSignedAndUnsignedCurrentRepresentations() throws {
        let samples: [Any] = [-1_250, UInt32(bitPattern: -1_250), UInt64(bitPattern: -1_250)]
        for sample in samples {
            let detail = BatteryDetail(status: .battery, properties: ["Voltage": 12_000, "Amperage": sample])
            XCTAssertEqual(detail.milliamps, -1_250)
            XCTAssertEqual(detail.flow, .discharging)
            XCTAssertEqual(try XCTUnwrap(detail.estimatedWatts), 15, accuracy: 0.001)
        }
    }

    func testAdapterRatingAndBatteryPowerRemainIndependent() throws {
        let detail = BatteryDetail(status: .charging, properties: ["Voltage": 11_500, "Amperage": 2_000], adapter: 90)
        XCTAssertEqual(detail.adapterWatts, 90)
        XCTAssertEqual(detail.flow, .charging)
        XCTAssertEqual(try XCTUnwrap(detail.estimatedWatts), 23, accuracy: 0.001)
    }

    func testNoEstimateWhenPowerStateAndCurrentDisagree() {
        let samples: [(BatterySnapshot.Status, Int)] = [
            (.charging, -850), (.battery, 24), (.battery, 0), (.charged, 900), (.unknown, -120)
        ]
        for (status, current) in samples {
            let detail = BatteryDetail(status: status, properties: ["Voltage": 12_345, "Amperage": current])
            XCTAssertEqual(detail.milliamps, current)
            XCTAssertNil(detail.flow)
            XCTAssertNil(detail.estimatedWatts)
        }
        let idle = BatteryDetail(status: .idle, properties: ["Voltage": 12_000, "Amperage": 0])
        XCTAssertEqual(idle.flow, .idle)
        XCTAssertEqual(idle.estimatedWatts, 0)
    }
}
