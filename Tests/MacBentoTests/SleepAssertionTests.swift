/**
 * [INPUT]: 合成 IOKit 进程字典，包含新旧请求类型、开关级别、无效进程编号和模拟隐私字段。
 * [OUTPUT]: 验证按编号归并、类型优先级、请求计数、空结果和短名称缺测。
 * [POS]: Power 离线测试。只调用快照转换，不读取运行中的进程或更改电源状态。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation
import XCTest
@testable import MacBento

final class SleepAssertionTests: XCTestCase {
    private let display = "PreventUserIdleDisplaySleep"
    private let idle = "PreventUserIdleSystemSleep"

    func testGroupsByProcessAndCountsEachKindWithoutCountingDisplayTwice() {
        let time = Date(timeIntervalSince1970: 1234)
        let snapshot = SleepAssertions(byProcess: [
            880: [
                ["AssertType": idle, "AssertLevel": 255, "Process Name": "Player"],
                ["AssertType": "NoIdleSleepAssertion", "AssertLevel": 255],
                ["AssertType": "NoDisplaySleepAssertion", "AssertLevel": 255],
                ["AssertType": display, "AssertLevel": 255]
            ],
            4: [
                ["AssertType": "NetworkClientActive", "AssertLevel": 255, "Process Name": "Player"],
                ["AssertType": "PreventSystemSleep", "AssertLevel": 255]
            ]
        ] as NSDictionary, sampledAt: time)
        XCTAssertEqual(snapshot.sampledAt, time)
        XCTAssertEqual(snapshot.owners.map(\.id), [4, 880])
        XCTAssertEqual(snapshot.owners.compactMap(\.name), ["Player", "Player"])
        XCTAssertEqual(snapshot.owners.first?.counts, [.network: 1, .system: 1])
        XCTAssertEqual(snapshot.owners.last?.counts, [.idle: 2, .display: 2])
    }

    func testUsesReclassifiedTypeAndSurvivesInvalidNeighbors() {
        let snapshot = SleepAssertions(byProcess: [
            80: [
                false,
                ["AssertType": idle, "AssertLevel": 255, "AssertionTrueType": display],
                ["AssertType": idle, "AssertLevel": 255, "AssertionTrueType": "UserIsActive"],
                ["AssertType": display, "AssertLevel": 0],
                ["AssertType": idle, "AssertLevel": 1],
                ["AssertType": idle, "AssertLevel": "255"],
                ["AssertType": idle],
                ["AssertLevel": 255]
            ] as [Any]
        ] as NSDictionary)
        XCTAssertEqual(snapshot.owners.count, 1)
        XCTAssertEqual(snapshot.owners.first?.counts, [.display: 1])
    }

    func testSuccessfulEmptyReadAndUnrelatedRequestsDoNotInventOwners() {
        let active = [["AssertType": idle, "AssertLevel": 255]]
        let entries: NSDictionary = [
            -1: active,
            Int64(Int32.max) + 1: active,
            2.5: active,
            "4": active,
            8: "missing",
            10: [
                ["AssertType": "PreventDiskIdle", "AssertLevel": 255],
                ["AssertType": "UserIsActive", "AssertLevel": 255],
                ["AssertType": idle, "AssertLevel": 0]
            ]
        ]
        XCTAssertTrue(SleepAssertions(byProcess: [:]).owners.isEmpty)
        XCTAssertTrue(SleepAssertions(byProcess: entries).owners.isEmpty)
    }

    func testMissingShortNameNeverFallsBackToPrivateTextOrAPath() {
        let record: [String: Any] = [
            "AssertType": idle, "AssertLevel": 255, "AssertName": "private name",
            "Details": "private details", "HumanReadableReason": "private reason"
        ]
        let entries: NSDictionary = [
            10: [record],
            11: [record.merging(["Process Name": "/private/app"]) { _, rhs in rhs }],
            12: [record.merging(["Process Name": "name\nprivate line"]) { _, rhs in rhs }]
        ]
        let snapshot = SleepAssertions(byProcess: entries)
        XCTAssertEqual(snapshot.owners.map(\.id), [10, 11, 12])
        XCTAssertTrue(snapshot.owners.compactMap(\.name).isEmpty)
        XCTAssertFalse(String(describing: snapshot).contains("private"))
    }
}
