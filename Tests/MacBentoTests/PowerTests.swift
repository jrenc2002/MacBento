/**
 * [INPUT]: 合成的 IOKit 电源描述。覆盖电池、外部供电和系统未提供的字段。
 * [OUTPUT]: 验证内建电池筛选、容量换算、充放电估时与菜单缺测显示。
 * [POS]: Power 离线测试。不连接电池驱动，不创建电源事件源。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
import IOKit.ps
@testable import MacBento

final class PowerTests: XCTestCase {
    private var battery: [String: Any] {
        [kIOPSTypeKey: kIOPSInternalBatteryType, kIOPSIsPresentKey: true,
         kIOPSCurrentCapacityKey: 3_900, kIOPSMaxCapacityKey: 6_000,
         kIOPSPowerSourceStateKey: kIOPSBatteryPowerValue, kIOPSIsChargingKey: false,
         kIOPSTimeToEmptyKey: 185, kIOPSTimeToFullChargeKey: 24]
    }

    private func snapshot(_ changes: [String: Any]) -> BatterySnapshot {
        BatterySnapshot(sources: [battery.merging(changes) { _, value in value }])
    }

    func testIgnoreUPSAndMissingBatterySlots() {
        let ups: [String: Any] = [kIOPSTypeKey: kIOPSUPSType, kIOPSCurrentCapacityKey: 99]
        let empty: [String: Any] = [kIOPSTypeKey: kIOPSInternalBatteryType, kIOPSIsPresentKey: false]
        XCTAssertNil(BatterySnapshot(sources: [ups, empty]).menuTitle)
        XCTAssertEqual(BatterySnapshot(sources: [ups, empty]).status, .absent)
        XCTAssertEqual(BatterySnapshot(sources: nil).status, .unavailable)
        XCTAssertEqual(BatterySnapshot(sources: [ups, empty, battery]).menuTitle, "电池 65% · 电池供电")
    }

    func testCapacityIsRelativeToMaximumAndUnknownIsNotZero() {
        XCTAssertEqual(snapshot([kIOPSCurrentCapacityKey: 0]).percent, 0)
        XCTAssertEqual(snapshot([kIOPSCurrentCapacityKey: 2, kIOPSMaxCapacityKey: 3]).percent, 67)
        for value in [-1, 6001, true, 0.4, "0"] as [Any] {
            XCTAssertNil(snapshot([kIOPSCurrentCapacityKey: value]).percent)
        }
        let missing = snapshot([kIOPSMaxCapacityKey: 0])
        XCTAssertNil(missing.percent)
        XCTAssertEqual(missing.menuTitle, "电量未提供 · 电池供电")
    }

    func testOnlyUseEstimateForActiveDirection() {
        let charging = snapshot([kIOPSPowerSourceStateKey: kIOPSACPowerValue, kIOPSIsChargingKey: true])
        XCTAssertEqual(charging.status, .charging)
        XCTAssertEqual(charging.estimate, "预计充满 24 分钟")
        XCTAssertEqual(snapshot([:]).estimate, "预计可用 3 小时 5 分钟")
        XCTAssertNil(snapshot([kIOPSIsChargingKey: true]).estimate)
        XCTAssertNil(snapshot([kIOPSPowerSourceStateKey: kIOPSOffLineValue]).estimate)
    }

    func testPowerConnectedDoesNotMeanCharged() {
        let idle = snapshot([kIOPSPowerSourceStateKey: kIOPSACPowerValue])
        XCTAssertEqual(idle.status, .idle)
        XCTAssertNil(idle.estimate)
        let full = snapshot([kIOPSPowerSourceStateKey: kIOPSACPowerValue, kIOPSIsChargedKey: true,
                             kIOPSCurrentCapacityKey: 5_820])
        XCTAssertEqual(full.status, .charged)
        XCTAssertEqual(full.percent, 97)
        XCTAssertNil(full.estimate)
        let partial = BatterySnapshot(sources: [[kIOPSTypeKey: kIOPSInternalBatteryType,
                                                 kIOPSPowerSourceStateKey: kIOPSACPowerValue]])
        XCTAssertEqual(partial.status, .connected)
        XCTAssertNil(partial.estimate)
    }

    func testTimeEstimatesDistinguishCalculatingAndMissing() {
        XCTAssertEqual(snapshot([kIOPSTimeToEmptyKey: -1]).estimate, "系统正在估算时间")
        XCTAssertEqual(snapshot([kIOPSTimeToEmptyKey: 0]).estimate, "预计可用不足 1 分钟")
        XCTAssertEqual(snapshot([kIOPSTimeToEmptyKey: 120]).estimate, "预计可用 2 小时")
        XCTAssertEqual(snapshot([kIOPSTimeToEmptyKey: NSNull()]).estimate, "预计可用时间未提供")
        XCTAssertEqual(snapshot([kIOPSTimeToEmptyKey: -2]).estimate, "预计可用时间未提供")
    }

    func testHealthReadsOnlyReportedConditions() {
        XCTAssertNil(snapshot([:]).health)
        XCTAssertEqual(snapshot([kIOPSBatteryHealthKey: kIOPSGoodValue]).health, "正常")
        XCTAssertEqual(snapshot([kIOPSBatteryHealthKey: kIOPSGoodValue,
                                 kIOPSBatteryHealthConditionKey: kIOPSCheckBatteryValue]).health, "建议检修")
        XCTAssertNil(snapshot([kIOPSBatteryHealthKey: "unknown"]).health)
    }
}
