/**
 * [INPUT]: 合成进程计数、Mach 时基和可见性事件。内存采样器模拟计数中断与恢复。
 * [OUTPUT]: 验证磁盘速率、计数损坏隔离、编号复用、缺测排序和采样会话清理。
 * [POS]: Activity 的离线回归测试。只调用可注入的采样入口，不枚举进程或读取磁盘。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

private func diskFrame(_ rows: [ProcessReading]) -> ActivityFrame {
    let system = SystemReading(cpu: 10, memoryUsed: 2, memoryTotal: 8, swapUsed: nil,
                               diskFree: nil, diskTotal: nil, receivedPerSecond: nil, sentPerSecond: nil)
    return ActivityFrame(system: system, processes: rows)
}

private actor DiskSamplerFixture: ActivitySampling {
    private var meter = ProcessMeter()
    private let seeded: Bool

    init(seeded: Bool) { self.seeded = seeded }

    func read() -> ActivityFrame {
        // 首次显示模拟已采集两帧。恢复与重新显示时从空基线开始。
        if seeded {
            _ = meter.sample([3], secondsPerTick: 1) { _ in
                ("示例", .init(started: 1, sampled: 10, user: 0, system: 0, readBytes: 2, writtenBytes: 8), 128)
            }
        }
        let rows = meter.sample([3], secondsPerTick: 1) { _ in
            ("示例", .init(started: 1, sampled: 12, user: 0, system: 0, readBytes: 8, writtenBytes: 16), 128)
        }
        return diskFrame(rows)
    }
}

final class DiskActivityTests: XCTestCase {
    private typealias Counts = ProcessMeter.Counters

    func testOneReadPerPIDUsesActualTickPeriod() throws {
        var meter = ProcessMeter()
        var reads = 0
        let base = 125.0 / 3 / 1e9
        let first = meter.sample([8, 8], secondsPerTick: base) { _ in
            reads += 1
            return ("示例", Counts(started: 4, sampled: 10, user: 0, system: 0, readBytes: 8, writtenBytes: 4), 512)
        }
        let initial = try XCTUnwrap(first.first)
        XCTAssertNil(initial.readPerSecond)
        XCTAssertNil(initial.writtenPerSecond)
        let second = meter.sample([8, 8], secondsPerTick: base) { _ in
            reads += 1
            return ("示例", Counts(started: 4, sampled: 12_000_010, user: 6_000_000, system: 0,
                                 readBytes: 520, writtenBytes: 4), 900)
        }
        XCTAssertEqual(reads, 2)
        let row = try XCTUnwrap(second.first)
        XCTAssertEqual(try XCTUnwrap(row.readPerSecond), 1024, accuracy: 1e-8)
        XCTAssertEqual(row.writtenPerSecond, 0)
        XCTAssertEqual(row.cpu, 50)
        XCTAssertEqual(row.footprint, 900)
    }

    func testReusedAndTemporarilyUnreadableIDsNeedFreshBaselines() {
        var meter = ProcessMeter()
        _ = meter.sample([4, 5], secondsPerTick: 1) { _ in
            ("同名", Counts(started: 1, sampled: 10, user: 0, system: 0, readBytes: 1, writtenBytes: 1), 32)
        }
        let second = meter.sample([4, 5], secondsPerTick: 1) { id in
            guard id == 4 else { return nil }
            return ("同名", Counts(started: 11, sampled: 12, user: 0, system: 0, readBytes: 4, writtenBytes: 4), 32)
        }
        XCTAssertEqual(second.map(\.readPerSecond), [nil])
        XCTAssertEqual(second.map(\.writtenPerSecond), [nil])
        let third = meter.sample([4, 5], secondsPerTick: 1) { id in
            ("同名", Counts(started: id == 4 ? 11 : 1, sampled: 14, user: 0, system: 0,
                          readBytes: 8, writtenBytes: 10), 32)
        }
        XCTAssertEqual(third.map(\.readPerSecond), [2, nil])
        XCTAssertEqual(third.map(\.writtenPerSecond), [3, nil])
    }

    func testFaultsStayWithinOneDirectionAndLargeCountersKeepPrecision() {
        let old = Counts(started: 1, sampled: 2, user: 0, system: 0, readBytes: .max, writtenBytes: .max - 1)
        var next = Counts(started: 1, sampled: 4, user: 1, system: 1, readBytes: 1, writtenBytes: .max)
        let rates = next.diskRates(since: old, secondsPerTick: 1)
        XCTAssertNil(rates.read)
        XCTAssertEqual(rates.written, 0.5)
        XCTAssertEqual(next.percent(since: old), 100)
        next.readBytes = .max
        next.writtenBytes = nil
        let missing = next.diskRates(since: old, secondsPerTick: 1)
        XCTAssertEqual(missing.read, 0)
        XCTAssertNil(missing.written)
    }

    func testInvalidIntervalsAndOversizedRatesAreUnknown() {
        let old = Counts(started: 1, sampled: 2, user: 0, system: 0, readBytes: 0, writtenBytes: 1)
        let next = Counts(started: 1, sampled: 3, user: 0, system: 0, readBytes: .max, writtenBytes: 2)
        XCTAssertNil(next.diskRates(since: old, secondsPerTick: 1).read)
        XCTAssertNil(next.diskRates(since: next, secondsPerTick: 1).written)
        XCTAssertNil(old.diskRates(since: next, secondsPerTick: 1).read)
        let times: [Double?] = [nil, 0, -1, .nan, .infinity, .leastNonzeroMagnitude]
        for time in times {
            XCTAssertNil(next.diskRates(since: old, secondsPerTick: time).written)
        }
        XCTAssertEqual(ActivityUnits.rate(nil), "—")
        XCTAssertEqual(ActivityUnits.rate(.infinity), "—")
        XCTAssertEqual(ActivityUnits.rate(Double(Int64.max)), "—")
        XCTAssertEqual(ActivityUnits.rate(0), "0 B/s")
        XCTAssertEqual(ActivityUnits.rate(0.5), "<1 B/s")
    }

    func testRateOrderPutsUnknownLastAndKeepsSearchAndTieBreaks() {
        let frame = diskFrame([
            .init(id: 8, name: "One", cpu: nil, footprint: 90),
            .init(id: 9, name: "Two", cpu: nil, footprint: 8, readPerSecond: 0, writtenPerSecond: 40),
            .init(id: 6, name: "Test", cpu: nil, footprint: 8, readPerSecond: 30, writtenPerSecond: 40),
            .init(id: 5, name: "Test 2", cpu: nil, footprint: 16, readPerSecond: 30, writtenPerSecond: 0)
        ])
        XCTAssertEqual(frame.ranked(by: .read, query: "").map(\.id), [5, 6, 9, 8])
        XCTAssertEqual(frame.ranked(by: .write, query: "").map(\.id), [6, 9, 5, 8])
        XCTAssertEqual(frame.ranked(by: .write, query: "test").map(\.id), [6, 5])
        XCTAssertEqual(frame.ranked(by: .read, query: "8").map(\.id), [8])
    }

    @MainActor func testPauseFreezesRatesResumeResetsAndHidingClears() async throws {
        var starts = 0
        let session = ActivitySession {
            starts += 1
            return DiskSamplerFixture(seeded: starts == 1)
        }
        defer { session.setVisible(false) }
        session.setVisible(true)
        for _ in 0..<100 where session.frame == nil { try await Task.sleep(for: .milliseconds(5)) }
        session.paused = true
        XCTAssertEqual(session.frame?.processes.first?.readPerSecond, 3)
        XCTAssertEqual(session.frame?.processes.first?.writtenPerSecond, 4)
        session.paused = false
        for _ in 0..<100 where session.frame?.processes.first?.readPerSecond != nil {
            try await Task.sleep(for: .milliseconds(5))
        }
        let fresh = try XCTUnwrap(session.frame?.processes.first)
        XCTAssertNil(fresh.readPerSecond)
        XCTAssertNil(fresh.writtenPerSecond)
        XCTAssertEqual(starts, 2)
        session.setVisible(false)
        await Task.yield()
        XCTAssertNil(session.frame)
        XCTAssertTrue(session.cpuHistory.isEmpty && session.memoryHistory.isEmpty)
    }
}
