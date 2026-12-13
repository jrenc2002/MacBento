/**
 * [INPUT]: 手造进程行和连续时钟刻度。逐列注入缺测、零值与多核负载。
 * [OUTPUT]: 验证进程身份、暂停、离页清空、读写缺口及四项峰值的滚动范围。
 * [POS]: Activity 进程趋势离线测试。只传单行，不访问进程表或窗口。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class ProcessTrendTests: XCTestCase {
    private let start = ContinuousClock.now

    private func row(_ pid: Int32 = 1, started: UInt64 = 10, cpu: Double? = nil, bytes: UInt64 = 24,
                     read: Double? = nil, write: Double? = nil) -> ProcessReading {
        ProcessReading(id: pid, name: "示例", cpu: cpu, footprint: bytes,
                       readPerSecond: read, writtenPerSecond: write, started: started)
    }

    func testOnePointPerLiveFrameAndNoHistoryAfterHiding() {
        var trend = ProcessTrend()
        trend.record(row(cpu: 220), at: start, paused: false)
        trend.record(row(cpu: 400), at: start, paused: false)
        trend.record(row(cpu: 500), at: start - .seconds(1), paused: false)
        trend.record(row(cpu: 600), at: start + .seconds(1), paused: true)
        XCTAssertEqual(trend.points.count, 1)
        XCTAssertEqual(trend.peak(.cpu), 220)
        trend.clear()
        XCTAssertTrue(trend.points.isEmpty)
        XCTAssertEqual(trend.points.capacity, 0)
        XCTAssertNil(trend.peak(.memory))
    }

    func testChangingProcessEvenWhilePausedDropsAllPreviousPoints() {
        var trend = ProcessTrend()
        trend.record(row(1, cpu: 200), at: start, paused: false)
        XCTAssertFalse(trend.matches(row(2)))
        trend.record(row(2), at: start, paused: true)
        XCTAssertTrue(trend.points.isEmpty)
        trend.record(row(2, cpu: 10), at: start + .seconds(1), paused: false)
        XCTAssertEqual(trend.peak(.cpu), 10)
        trend.record(row(1, cpu: 2), at: start + .seconds(1), paused: false)
        XCTAssertEqual(trend.peak(.cpu), 2)
    }

    func testReusedPIDAndUnverifiedStartNeverShareHistory() {
        var trend = ProcessTrend()
        trend.record(row(cpu: 200), at: start, paused: false)
        XCTAssertFalse(trend.matches(row(started: 20)))
        trend.record(row(started: 20), at: start + .seconds(1), paused: false)
        XCTAssertEqual(trend.points.count, 1)
        XCTAssertNil(trend.peak(.cpu))
        trend.record(row(started: 0), at: start + .seconds(2), paused: false)
        XCTAssertTrue(trend.points.isEmpty)
    }

    func testMissingRatesKeepIndependentGapsAndZeroStaysMeasurable() {
        var trend = ProcessTrend()
        trend.record(row(read: 12), at: start, paused: false)
        trend.record(row(cpu: 240, write: 0), at: start + .seconds(1), paused: false)
        trend.record(row(cpu: 60, read: 3), at: start + .seconds(2), paused: false)
        XCTAssertEqual(trend.points.map { $0.value(.read) }, [12, nil, 3])
        XCTAssertEqual(trend.points.map { $0.value(.write) }, [nil, 0, nil])
        XCTAssertEqual(trend.peak(.write), 0)
        XCTAssertEqual(trend.peak(.read), 12)
        XCTAssertEqual(trend.peak(.cpu), 240)
        XCTAssertEqual(trend.peak(.memory), 24)
    }

    func testPeakExpiresWithItsFrameAndHistoryNeverRetainsNames() {
        var trend = ProcessTrend()
        for index in 0..<90 {
            let value = 100 - index
            trend.record(row(cpu: Double(value), bytes: UInt64(value)),
                         at: start + .seconds(index), paused: false)
        }
        XCTAssertEqual(trend.points.count, 30)
        XCTAssertEqual(trend.peak(.cpu), 40)
        XCTAssertEqual(trend.peak(.memory), 40)
        XCTAssertLessThan(MemoryLayout<ProcessTrend.Point>.stride, MemoryLayout<ProcessReading>.stride)
    }
}
