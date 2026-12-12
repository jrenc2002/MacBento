/**
 * [INPUT]: 内存计数器和模拟可见性事件。无需创建窗口或访问真实进程。
 * [OUTPUT]: 验证按需启动、重复通知、暂停、隐藏清空、会话释放和排序筛选。
 * [POS]: Activity 生命周期回归测试。用独立采样器隔离系统读数。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

private actor MockActivity: ActivitySampling {
    nonisolated static let frame = ActivityFrame(
        system: SystemReading(cpu: 37, memoryUsed: 20, memoryTotal: 100, swapUsed: nil, diskFree: nil,
                              diskTotal: nil, receivedPerSecond: nil, sentPerSecond: nil),
        processes: [
            ProcessReading(id: 21, name: "Alpha", cpu: nil, footprint: 600),
            ProcessReading(id: 31, name: "Beta", cpu: 150, footprint: 300),
            ProcessReading(id: 43, name: "Alpha helper", cpu: 0, footprint: 600)
        ])
    func read() -> ActivityFrame { Self.frame }
}

final class ActivitySessionTests: XCTestCase {
    @MainActor func testSamplerExistsOnlyWhileVisibleAndUnpaused() async throws {
        var launches = 0
        weak var probe: MockActivity?
        let session = ActivitySession {
            launches += 1
            let meter = MockActivity()
            probe = meter
            return meter
        }
        XCTAssertEqual(launches, 0)
        session.setVisible(false)
        session.interval = 2
        XCTAssertEqual(launches, 0)
        session.setVisible(true)
        session.setVisible(true)
        XCTAssertEqual(launches, 1)
        for _ in 0..<100 where session.frame == nil { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(session.frame?.processes.count, 3)
        XCTAssertEqual(session.cpuHistory, [0.37])
        XCTAssertEqual(session.memoryHistory, [0.2])
        session.paused = true
        for _ in 0..<100 where probe != nil { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertNil(probe)
        XCTAssertNotNil(session.frame)
        session.setVisible(false)
        XCTAssertNil(session.frame)
        XCTAssertTrue(session.cpuHistory.isEmpty && session.memoryHistory.isEmpty)
        session.setVisible(true)
        XCTAssertEqual(launches, 1)
        session.paused = false
        XCTAssertEqual(launches, 2)
        session.setVisible(false)
        for _ in 0..<100 where probe != nil { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertNil(probe)
        XCTAssertNil(session.frame)
    }

    func testRankingHandlesMissingCountersTiesAndSearch() {
        let sample = MockActivity.frame
        XCTAssertEqual(sample.ranked(by: .cpu, query: "").map(\.id), [31, 43, 21])
        XCTAssertEqual(sample.ranked(by: .memory, query: " ALPHA ").map(\.id), [21, 43])
        XCTAssertEqual(sample.ranked(by: .memory, query: "31").map(\.id), [31])
        XCTAssertTrue(sample.ranked(by: .memory, query: "9").isEmpty)
    }

    @MainActor func testHistoryDoesNotGrowWithSessionLength() async {
        var history: [Double] = []
        for index in 1...100 { ActivitySession.push(Double(index) / 100, into: &history) }
        XCTAssertEqual(history.count, 30)
        XCTAssertEqual(history.first, 0.71)
        XCTAssertEqual(history.last, 1)
    }
}
