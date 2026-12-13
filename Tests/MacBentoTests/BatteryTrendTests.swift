/**
 * [INPUT]: 合成电量、充放电状态及驱动电压和电流。用连续时钟生成采样间隔。
 * [OUTPUT]: 验证功率方向、读数缺失、时间缺口、十分钟上限、按需采样与会话释放。
 * [POS]: Power 趋势回归。不订阅电源事件，不读真实电池。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class BatteryTrendTests: XCTestCase {
    private let start = ContinuousClock.now

    private func point(_ seconds: Int, percent: Int? = 40, current: Int? = -1_000,
                       status: BatterySnapshot.Status = .battery) -> BatteryTrend.Point {
        var properties = ["Voltage": 12_000]
        properties["Amperage"] = current
        let detail = BatteryDetail(status: status, properties: properties)
        return BatteryTrend.Point(percent: percent, detail: detail, at: start + .seconds(seconds))
    }

    func testBatteryWattsPreserveDirectionIdleAndMissing() {
        XCTAssertEqual(point(0).watts, -12)
        XCTAssertEqual(point(10, current: 1_250, status: .charging).watts, 15)
        XCTAssertEqual(point(20, current: 0, status: .idle).watts, 0)
        XCTAssertNil(point(30, current: 1_250).watts)
        XCTAssertNil(point(40, current: nil).watts)
        XCTAssertNil(BatteryTrend.Point(percent: 25, detail: nil).watts)
        XCTAssertNil(point(50, percent: nil).percent)
        XCTAssertEqual(point(60, percent: 0).percent, 0)
    }

    func testEachCurveBreaksOnItsOwnMissingDataAndBothBreakAfterSleep() {
        var history = BatteryTrend()
        for sample in [point(0), point(10, percent: nil), point(20), point(30, current: nil),
                       point(40), point(95), point(105)] {
            history.append(sample)
        }
        XCTAssertEqual(history.segments(\.watts).map(\.count), [3, 1, 2])
        XCTAssertEqual(history.segments(\.percent).map(\.count), [1, 3, 2])
        XCTAssertEqual(history.span, .seconds(105))
    }

    func testTenMinutesAtActualSampleTimesNeverBackfills() {
        var history = BatteryTrend()
        XCTAssertTrue(history.points.isEmpty)
        history.append(point(0))
        history.append(point(0))
        history.append(point(-10))
        XCTAssertEqual(history.points.count, 1)
        XCTAssertEqual(history.span, .zero)
        for seconds in stride(from: 10, through: 4_000, by: 10) {
            history.append(point(seconds))
        }
        XCTAssertEqual(history.points.count, 61)
        XCTAssertEqual(history.span, .seconds(600))
        XCTAssertEqual(history.points.first?.at, start + .seconds(3_400))
        history.append(point(4_601))
        XCTAssertEqual(history.points.count, 1)
        XCTAssertEqual(history.span, .zero)
    }

    @MainActor func testStartOnceStopAndReopenWithFreshHistory() async {
        let session = BatteryTrendSession()
        XCTAssertNil(session.history)
        var calls = 0
        let read = { self.point(10 * calls, percent: calls) }
        session.start { calls += 1; return read() }
        session.start { XCTFail("重复启动"); return nil }
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(session.history?.points.first?.percent, 1)
        session.stop()
        session.stop()
        XCTAssertNil(session.history)
        session.start { calls += 1; return read() }
        XCTAssertEqual(calls, 2)
        XCTAssertEqual(session.history?.points.count, 1)
        XCTAssertEqual(session.history?.points.first?.percent, 2)
        session.stop()
        session.start { nil }
        XCTAssertNil(session.history)
        await Task.yield()
        XCTAssertNil(session.history)
    }

    @MainActor func testWaitingForNextSampleDoesNotRetainSession() async {
        weak var probe: BatteryTrendSession?
        do {
            let session = BatteryTrendSession()
            probe = session
            session.start { self.point(0) }
            await Task.yield()
            XCTAssertNotNil(session.history)
        }
        XCTAssertNil(probe)
    }
}
