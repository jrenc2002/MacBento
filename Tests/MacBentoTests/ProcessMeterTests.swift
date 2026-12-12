/**
 * [INPUT]: 合成进程编号、启动时刻和资源计数。用闭包模拟系统读数与失败。
 * [OUTPUT]: 核对多核百分比、编号复用、重复编号首次读取失败、缺测、批量退出后的容量和计数边界。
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

    func testUnreadableDuplicateIsNotRetriedOrCarriedIntoNextSample() {
        var meter = ProcessMeter()
        func counts(_ time: UInt64) -> Counts {
            Counts(started: 1, sampled: time, user: time, system: 0, readBytes: time, writtenBytes: time)
        }
        _ = meter.sample([8, 20]) { _ in ("初始", counts(1), 32) }
        var reads = 0
        let now = meter.sample([8, 8]) { _ in
            reads += 1
            return reads == 1 ? nil : ("重复", counts(2), 32)
        }
        XCTAssertEqual(reads, 1)
        XCTAssertTrue(now.isEmpty)
        let next = meter.sample([8, 20], secondsPerTick: 1) { _ in ("重现", counts(3), 32) }
        XCTAssertEqual(next.map(\.cpu), [nil, nil])
        XCTAssertEqual(next.map(\.readPerSecond), [nil, nil])
        XCTAssertEqual(next.map(\.writtenPerSecond), [nil, nil])
    }

    func testBaselineShrinksAfterSpikeWithoutResettingSurvivors() throws {
        var meter = ProcessMeter()
        for (index, count) in [2500, 540, 20, 0].enumerated() {
            let ids = (0..<Int32(count)).map { $0 }
            let rows = meter.sample(ids[...], secondsPerTick: 1) { _ in
                let t = UInt64(index)
                return ("示例", Counts(started: 1, sampled: 10 + t, user: t, system: 0, readBytes: 2 * t), 0)
            }
            // 只检查缓冲容量，不把可变计数表暴露给应用。
            let capacity = try XCTUnwrap(Mirror(reflecting: meter).children.compactMap {
                ($0.value as? [Int32: Counts])?.capacity
            }.first)
            let fresh = Dictionary<Int32, Counts>(minimumCapacity: count).capacity
            XCTAssertLessThanOrEqual(capacity, max(fresh, count * 2))
            XCTAssertEqual(rows.count, count)
            if index > 0 { XCTAssertTrue(rows.allSatisfy { $0.cpu == 100 && $0.readPerSecond == 2 }) }
        }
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
