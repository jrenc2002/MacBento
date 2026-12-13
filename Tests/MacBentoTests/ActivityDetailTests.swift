/**
 * [INPUT]: 合成任务、启动标记、关系编号和进程帧，不查询运行中的进程。
 * [OUTPUT]: 验证进程行字节数、按需取值、编号复用、缺测、子进程上限与取消。
 * [POS]: Activity 详情的离线测试。只在内存构建 Darwin 结构和模拟读取闭包。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Darwin
import XCTest
@testable import MacBento

final class ActivityDetailTests: XCTestCase {
    private func row(_ pid: pid_t = 8, started: UInt64 = 12) -> ProcessReading {
        ProcessReading(id: pid, name: "示例", cpu: nil, footprint: 80, started: started)
    }

    private func info(_ pid: pid_t = 8) -> proc_taskallinfo {
        var result = proc_taskallinfo()
        result.pbsd.pbi_pid = UInt32(pid)
        result.pbsd.pbi_ppid = 1
        result.pbsd.pbi_start_tvsec = 100
        result.ptinfo.pti_threadnum = 18
        result.ptinfo.pti_numrunning = 2
        return result
    }

    func testListRetainsStartWithoutGrowingRowsOrRereadingCounters() throws {
        struct Original {
            let id: Int32
            let name: String
            let cpu: Double?
            let footprint: UInt64
            var readPerSecond: Double?
            var writtenPerSecond: Double?
        }
        XCTAssertLessThanOrEqual(MemoryLayout<ProcessReading>.stride, MemoryLayout<Original>.stride)
        var meter = ProcessMeter()
        var calls = 0
        let rows = meter.sample([8, 8]) { _ in
            calls += 1
            return ("示例", .init(started: 12, sampled: 13, user: 2, system: 3), 80)
        }
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(ProcessIdentity(row()).resolve(in: rows)?.started, 12)
        XCTAssertNil(ProcessIdentity(row(started: 13)).resolve(in: rows))
        XCTAssertNil(ProcessIdentity(row(5)).resolve(in: rows))
    }

    func testOnlyVerifiedRelativesHaveNames() throws {
        var visited = [pid_t]()
        let detail = try XCTUnwrap(ProcessDetail.read(row(), rows: [row(1), row(2), row(4), row(6)], start: {
            visited.append($0)
            return $0 == 4 ? 88 : 12
        }, task: { self.info($0) }, list: { _ in [4, 2, 8, 4, -1, 3] }, now: 102))
        XCTAssertEqual(visited, [8, 2, 4, 1, 8])
        XCTAssertEqual(detail.parent, 1)
        XCTAssertEqual(detail.children, [2, 3, 4])
        XCTAssertEqual(detail.names, [1: "示例", 2: "示例"])
        XCTAssertEqual(detail.threads, 18)
        XCTAssertEqual(detail.running, 2)
        XCTAssertEqual(detail.uptime, 2)
    }

    func testChangedTargetNeverPublishesNewProcessAtOldPID() {
        for sequence: [UInt64?] in [[nil], [13], [12, 14], [12, nil]] {
            var values = sequence
            var reads = 0
            let detail = ProcessDetail.read(row(), rows: [], start: { _ in values.removeFirst() }, task: {
                reads += 1
                return self.info($0)
            }, list: { _ in [] }, now: 123)
            XCTAssertNil(detail)
            XCTAssertEqual(reads, sequence.count - 1)
        }
        XCTAssertNil(ProcessDetail.read(row(), rows: [], start: { _ in 12 }, task: { _ in self.info(5) },
                                        list: { _ in XCTFail(); return [] }, now: 102))
    }

    func testUnreadableAndMalformedFieldsStayUnknown() throws {
        var task = info()
        task.ptinfo.pti_numrunning = 20
        let result = try XCTUnwrap(ProcessDetail.read(row(), rows: [], start: { _ in 12 }, task: { _ in task },
                                                       list: { _ in nil }, now: 90))
        XCTAssertNil(result.children)
        XCTAssertNil(result.uptime)
        XCTAssertNil(result.running)
        XCTAssertEqual(result.threads, 18)
        XCTAssertFalse(result.truncated)
    }

    func testKernelByteCountAndChildLimit() throws {
        XCTAssertNil(ProcessDetail.childIDs([1, 2], bytes: -1))
        XCTAssertNil(ProcessDetail.childIDs([1, 2], bytes: 5))
        XCTAssertNil(ProcessDetail.childIDs([1, 2], bytes: 12))
        XCTAssertEqual(ProcessDetail.childIDs([1, 2], bytes: 4), [1])
        XCTAssertEqual(ProcessDetail.childIDs([1, 2], bytes: 0), [])
        let item = try XCTUnwrap(ProcessDetail.read(row(), rows: [], start: { _ in 12 }, task: { self.info($0) },
                                                     list: { _ in Array(100...116) }, now: 300))
        XCTAssertEqual(item.children?.count, ProcessDetail.childLimit)
        XCTAssertTrue(item.truncated)
    }

    @MainActor func testElapsedClock() {
        XCTAssertEqual(ActivityDetailView.elapsed(nil), "—")
        XCTAssertEqual(ActivityDetailView.elapsed(0), "00:00:00")
        XCTAssertEqual(ActivityDetailView.elapsed(90_061), "1 天 01:01:01")
    }

    func testCancellationDiscardsCompletedTask() async {
        let expected = row()
        let raw = info()
        let work = Task {
            ProcessDetail.read(expected, rows: [], start: { _ in 12 }, task: { _ in raw }, list: { _ in
                withUnsafeCurrentTask { $0?.cancel() }
                return []
            }, now: 123)
        }
        let result = await work.value
        XCTAssertNil(result)
    }
}
