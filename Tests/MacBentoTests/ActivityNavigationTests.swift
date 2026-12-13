/**
 * [INPUT]: 合成进程帧和已核验的亲属名称。两帧可复用编号，独立改变启动时刻。
 * [OUTPUT]: 验证父子跳转、帧切换、暂停时返回、编号复用和返回记录上限。
 * [POS]: Activity 详情导航的离线测试。只使用内存数据，不读取系统进程。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class ActivityNavigationTests: XCTestCase {
    private func row(_ pid: Int32, started: UInt64 = 10) -> ProcessReading {
        ProcessReading(id: pid, name: "示例", cpu: nil, footprint: 64, started: started)
    }

    private func frame(_ processes: [ProcessReading]) -> ActivityFrame {
        ActivityFrame(system: SystemReading(cpu: nil, memoryUsed: nil, memoryTotal: 0, swapUsed: nil,
                                            diskFree: nil, diskTotal: nil, receivedPerSecond: nil,
                                            sentPerSecond: nil), processes: processes)
    }

    private let detail = ProcessDetail(threads: 1, running: 0, uptime: 1, parent: 1, children: [3, 4, 5],
                                       truncated: false, names: [1: "示例", 3: "示例"])

    func testOnlyVerifiedRelativesInSameFrameCanOpen() {
        let current = frame([row(1), row(2), row(3), row(4)])
        let request = ActivityDetailRequest(row(2), in: current)
        XCTAssertEqual(request.target(1, detail: detail, in: current), ProcessIdentity(row(1)))
        XCTAssertEqual(request.target(3, detail: detail, in: current), ProcessIdentity(row(3)))
        XCTAssertNil(request.target(4, detail: detail, in: current))
        XCTAssertNil(request.target(5, detail: detail, in: current))
        XCTAssertNil(request.target(2, detail: detail, in: current))

        let newer = frame([row(1), row(2), row(3, started: 20)])
        XCTAssertNil(request.target(3, detail: detail, in: newer))
        XCTAssertNil(request.target(1, detail: detail, in: newer))
        XCTAssertNotEqual(request, ActivityDetailRequest(row(3), in: current))
    }

    func testPausedNavigationUsesFrozenRowsAndRestoresPreviousSelection() throws {
        let frozen = frame([row(1), row(2), row(3)])
        var navigation = ActivityNavigation()
        navigation.visit(ProcessIdentity(row(2)))
        let request = ActivityDetailRequest(row(2), in: frozen)
        navigation.visit(try XCTUnwrap(request.target(3, detail: detail, in: frozen)))
        XCTAssertTrue(navigation.nested)
        XCTAssertEqual(navigation.selected?.resolve(in: frozen.processes)?.id, 3)
        navigation.back()
        XCTAssertFalse(navigation.nested)
        XCTAssertEqual(navigation.selected, request.process)
        navigation.back()
        XCTAssertNil(navigation.selected)
    }

    func testNeitherOpeningNorReturningFollowsReusedPID() {
        var navigation = ActivityNavigation()
        navigation.visit(ProcessIdentity(row(2)))
        navigation.visit(ProcessIdentity(row(3)))
        let rows = [row(2, started: 11), row(3, started: 12)]
        XCTAssertNil(navigation.selected?.resolve(in: rows))
        navigation.back()
        XCTAssertNil(navigation.selected?.resolve(in: rows))
        navigation.back()
        XCTAssertNil(navigation.selected)
    }

    func testHistoryStaysBoundedAndCanBeDismissedAtOnce() {
        var navigation = ActivityNavigation()
        for i in 0..<100 { navigation.visit(ProcessIdentity(row(i.isMultiple(of: 2) ? 2 : 3))) }
        XCTAssertEqual(navigation.selected, ProcessIdentity(row(3)))
        for _ in 0..<ActivityNavigation.limit { navigation.back() }
        XCTAssertNil(navigation.selected)
        navigation.visit(ProcessIdentity(row(2)))
        navigation.visit(ProcessIdentity(row(3)))
        navigation.showList()
        XCTAssertNil(navigation.selected)
        XCTAssertFalse(navigation.nested)
    }
}
