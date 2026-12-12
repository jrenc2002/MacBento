/**
 * [INPUT]: 合成进程编号、启动时刻和资源计数。用闭包模拟系统读数与失败。
 * [OUTPUT]: 核对多核百分比、编号复用、缺测、进程消失和计数边界。
 * [POS]: Activity 的进程离线测试。不枚举或操作真实进程。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class ProcessMeterTests: XCTestCase {
    private typealias Counts = ProcessMeter.Counters

    func testFirstSampleAndMultipleCores() throws {
        var meter = ProcessMeter()
        let initial = meter.sample([8]) { _ in
            ("示例", Counts(started: 1, sampled: 100, user: 5, system: 3), 4096)
        }
        let first = try XCTUnwrap(initial.first)
        XCTAssertEqual(first.id, 8)
        XCTAssertEqual(first.name, "示例")
        XCTAssertNil(first.cpu)
        XCTAssertEqual(first.footprint, 4096)
        let second = meter.sample([8]) { _ in
            ("示例", Counts(started: 1, sampled: 200, user: 155, system: 28), 8192)
        }
        XCTAssertEqual(second.first?.cpu, 175)
        XCTAssertEqual(second.first?.footprint, 8192)
    }

    func testRepeatedPIDNeedsSameStartTime() {
        var meter = ProcessMeter()
        _ = meter.sample([9, 10]) { _ in
            ("同名", Counts(started: 1, sampled: 100, user: 2, system: 1), 0)
        }
        let rows = meter.sample([10, 9, 11]) { pid in
            ("同名", Counts(started: pid == 9 ? 120 : 1, sampled: 200, user: 2, system: 1), 0)
        }
        XCTAssertEqual(rows.map(\.cpu), [0, nil, nil])
    }

    func testMissingAndUnreadableProcessesLoseTheirBaseline() {
        var meter = ProcessMeter()
        let current = Counts(started: 1, sampled: 100, user: 1, system: 0)
        _ = meter.sample([1, 2, 3]) { _ in ("初始", current, 1) }
        let rows = meter.sample([2, 3, 3, -1]) { pid in
            pid == 2 ? nil : ("重复", Counts(started: 1, sampled: 150, user: 1, system: 0), 1)
        }
        XCTAssertEqual(rows.map(\.id), [3])
        let later = meter.sample([1, 2, 3]) { _ in
            ("恢复", Counts(started: 1, sampled: 200, user: 2, system: 1), 1)
        }
        XCTAssertEqual(later.map(\.cpu), [nil, nil, 4])
    }

    func testCounterRegressionAndInvalidInterval() {
        let current = Counts(started: 1, sampled: 20, user: 8, system: 2)
        XCTAssertNil(current.percent(since: current))
        XCTAssertNil(current.percent(since: Counts(started: 1, sampled: 21, user: 0, system: 0)))
        XCTAssertNil(current.percent(since: Counts(started: 1, sampled: 10, user: 9, system: 0)))
        XCTAssertNil(current.percent(since: Counts(started: 1, sampled: 10, user: 2, system: 3)))
    }

    func testSmallDeltaPreservesPrecisionNearUInt64Limit() {
        let old = Counts(started: 1, sampled: 20, user: .max - 1, system: .max - 1)
        let current = Counts(started: 1, sampled: 28, user: .max, system: .max)
        XCTAssertEqual(current.percent(since: old), 25)
    }
}
