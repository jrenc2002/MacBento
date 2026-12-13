/**
 * [INPUT]: 合成进程列表、部分缺测的磁盘读数和随轮次变化的可读范围。
 * [OUTPUT]: 验证每行占用、快照和计数表容量随可读进程数变化，核对失败重试和跨轮基线。
 * [POS]: Activity 的离线采样成本测试。不依赖实机负载或绝对耗时。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class ActivityCostTests: XCTestCase {
    private typealias Counts = ProcessMeter.Counters

    func testRowsPreserveUnknownAndZeroWithin64Bytes() {
        XCTAssertLessThanOrEqual(MemoryLayout<ProcessReading>.stride, 64)
        XCTAssertLessThanOrEqual(MemoryLayout<Counts>.stride, 64)
        XCTAssertLessThanOrEqual(MemoryLayout<ProcessMeter>.stride, 16)
        let rates: [Double?] = [nil, 0, 0.125, 1_000_000_000.25]
        for read in rates {
            for written in rates {
                let row = ProcessReading(id: 1, name: "示例", cpu: nil, footprint: 0,
                                         readPerSecond: read, writtenPerSecond: written)
                XCTAssertEqual(row.readPerSecond, read)
                XCTAssertEqual(row.writtenPerSecond, written)
            }
        }
    }

    func testSparseFramesReserveOnlyReadableRowsAndRecover() {
        let ids = (0..<760).map { Int32($0) }
        var meter = ProcessMeter()
        var lastCount = 0
        for (frame, input) in [(760, 760), (152, 152), (760, 760), (760, 152),
                               (760, 152), (760, 760), (760, 570), (760, 570), (760, 760)].enumerated() {
            let (listed, count) = input
            let time = UInt64(frame + 1)
            let rows = meter.sample(ids.prefix(listed), secondsPerTick: 1) { id in
                guard id < count else { return nil }
                return ("示例", Counts(started: UInt64(id), sampled: time, user: time, system: 0,
                                     readBytes: 2 * time), 32)
            }
            XCTAssertEqual(rows.count, count)
            // 重复缺测按可读行数预留。用本机同样的数组测量分配器的取整余量。
            if count == lastCount {
                var fresh = [ProcessReading]()
                fresh.reserveCapacity(count)
                XCTAssertLessThanOrEqual(rows.capacity, fresh.capacity)
            }
            let survivors = min(lastCount, count)
            XCTAssertTrue(rows.prefix(survivors).allSatisfy { $0.cpu == 100 && $0.readPerSecond == 2 })
            XCTAssertTrue(rows.dropFirst(survivors).allSatisfy { $0.cpu == nil && $0.readPerSecond == nil })
            lastCount = count
        }
    }

    func testOnlyReadableProcessesDetermineRetainedCapacity() throws {
        var meter = ProcessMeter()
        let ids = (0..<800).map { Int32($0) }
        var previous = 0
        for (frame, count) in [560, 561, 550, 20, 0, 560].enumerated() {
            let time = UInt64(frame + 1)
            let rows = meter.sample(ids[...], secondsPerTick: 1) { id in
                guard id < count else { return nil }
                return ("示例", Counts(started: 1, sampled: time, user: time, system: 0,
                                     readBytes: 2 * time, writtenBytes: time), 32)
            }
            let table = try XCTUnwrap(Mirror(reflecting: meter).children.compactMap {
                $0.value as? [Int32: Counts]
            }.first)
            XCTAssertEqual(table.count, count)
            let fresh = Dictionary<Int32, Counts>(minimumCapacity: count).capacity
            XCTAssertLessThanOrEqual(table.capacity, max(fresh, count * 2))
            XCTAssertEqual(rows.count, count)
            let survivors = min(previous, count)
            XCTAssertTrue(rows.prefix(survivors).allSatisfy { $0.cpu == 100 && $0.readPerSecond == 2 })
            XCTAssertTrue(rows.dropFirst(survivors).allSatisfy { $0.cpu == nil && $0.readPerSecond == nil })
            previous = count
        }
    }

    func testFullTableReplacementRetainsOnlyLateSurvivor() throws {
        var meter = ProcessMeter()
        let count = Dictionary<Int32, Counts>(minimumCapacity: 560).capacity
        let old = (0..<count).map { Int32($0) }
        let next = old.map { $0 + Int32(count) }
        for (frame, ids) in [old, Array(next.dropLast()) + [0], old.reversed().map { $0 }, next].enumerated() {
            let time = UInt64(frame + 1)
            let rows = meter.sample(ids[...], secondsPerTick: 1) { _ in
                ("示例", Counts(started: 1, sampled: time, user: time, system: 0, readBytes: time), 32)
            }
            XCTAssertEqual(rows.map(\.id), ids)
            let survivors = rows.filter { $0.cpu != nil }
            XCTAssertEqual(survivors.map(\.id), frame == 1 || frame == 2 ? [0] : [])
            XCTAssertTrue(survivors.allSatisfy { $0.cpu == 100 && $0.readPerSecond == 1 })
            let capacity = try XCTUnwrap(Mirror(reflecting: meter).children.compactMap {
                ($0.value as? [Int32: Counts])?.capacity
            }.first)
            XCTAssertEqual(capacity, count)
        }
    }

    func testSamplingPassesPreserveInputOrderAndReadEachIDOnce() {
        var meter = ProcessMeter()
        let ids: [Int32] = [Int32.max, 0, 7, -1, 0, 8, 7, Int32.max]
        for time in UInt64(1)...4 {
            var calls: [Int32] = []
            let rows = meter.sample(ids[...], secondsPerTick: 1) { id in
                calls.append(id)
                guard !(time == 2 && id == 7) else { return nil }
                return ("示例", Counts(started: 1, sampled: time, user: time, system: 0,
                                     readBytes: time, writtenBytes: 0), 0)
            }
            XCTAssertEqual(calls, [Int32.max, 0, 7, 8])
            XCTAssertEqual(rows.map(\.id), time == 2 ? [Int32.max, 0, 8] : calls)
            for row in rows {
                let continuous = time > 1 && !(time == 3 && row.id == 7)
                XCTAssertEqual(row.cpu, continuous ? 100 : nil)
                XCTAssertEqual(row.readPerSecond, continuous ? 1 : nil)
                XCTAssertEqual(row.writtenPerSecond, continuous ? 0 : nil)
            }
        }
    }
}
