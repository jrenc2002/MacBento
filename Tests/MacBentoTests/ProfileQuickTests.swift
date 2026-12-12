/**
 * [INPUT]: 内存偏好、临时文件与可替换的桌面快照模拟五个收藏位和系统安装清单。
 * [OUTPUT]: 覆盖指定试用、双向循环、枚举时失效、截止边界和用户在其他应用中更换配置。
 * [POS]: Color 快捷入口的离线测试。只检查选择与还原决策，不调用显示器读写或系统配置枚举。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation
import XCTest
@testable import MacBento

final class ProfileQuickTests: XCTestCase {
    private final class MemoryDefaults: UserDefaults {
        private var entries = [String: String]()
        override func string(forKey key: String) -> String? { entries[key] }
        override func set(_ value: Any?, forKey key: String) { entries[key] = value as? String }
        override func removeObject(forKey key: String) { entries[key] = nil }
    }

    private final class Shelf {
        let favorites = ProfileFavorites(displayUUID: "test-panel", defaults: MemoryDefaults())
        let folder: URL
        let files: [DisplayProfile]
        var source: ProfileQuickChoice.Source? = .init(selection: .factory, file: nil)
        var busy = false
        var scans = 0

        init() throws {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
            folder = directory
            files = try ["A", "B", "C", "D"].map { name in
                let file = directory.appendingPathComponent(name + ".icc")
                try Data().write(to: file)
                return DisplayProfile(id: file, name: name)
            }
        }

        deinit { try? FileManager.default.removeItem(at: folder) }

        func fill() throws {
            for (slot, index) in [0, 3, 1, 0, 2].enumerated() {
                try favorites.save(files[index].id, in: slot + 1, installed: files)
            }
            try FileManager.default.removeItem(at: files[3].id)
        }

        @MainActor
        func choose(_ choice: ProfileQuickChoice, duringScan: () -> Void = {}) async throws -> String {
            let result = try await choice.prepare(in: favorites, blocked: { self.busy }, source: { self.source }) {
                self.scans += 1
                duringScan()
                return self.files
            }
            return result.profile.name
        }
    }

    @MainActor
    func testDirectSlotDoesNotSkipOrRedirect() async throws {
        let shelf = try Shelf()
        try shelf.fill()
        let last = try await shelf.choose(.slot(5))
        let duplicate = try await shelf.choose(.slot(4))
        XCTAssertEqual(last, "C")
        XCTAssertEqual(duplicate, "A")
        do {
            _ = try await shelf.choose(.slot(2))
            XCTFail("失效收藏不能改选相邻配置。")
        } catch ProfileFavorites.Issue.unavailable {}
        shelf.source = .init(selection: .factory, file: shelf.files[0].id)
        do {
            _ = try await shelf.choose(.slot(4))
            XCTFail("出厂配置指向相同文件时不应切换。")
        } catch ProfileQuickChoice.Issue.current {}
    }

    @MainActor
    func testCyclingSkipsRemovedAndDuplicateFilesAndWraps() async throws {
        let shelf = try Shelf()
        try shelf.fill()
        for (index, forward, backward) in [(0, "B", "C"), (1, "C", "A"), (2, "A", "B")] {
            let file = shelf.files[index].id
            shelf.source = .init(selection: .custom(file), file: file)
            let next = try await shelf.choose(.next)
            let previous = try await shelf.choose(.previous)
            XCTAssertEqual(next, forward)
            XCTAssertEqual(previous, backward)
        }
        shelf.source = .init(selection: .factory, file: nil)
        let first = try await shelf.choose(.next)
        let last = try await shelf.choose(.previous)
        XCTAssertEqual(first, "A")
        XCTAssertEqual(last, "C")
    }

    @MainActor
    func testEmptyAndBusyRequestsSkipEnumeration() async throws {
        let shelf = try Shelf()
        for choice in [ProfileQuickChoice.next, .previous, .slot(1)] {
            do {
                _ = try await shelf.choose(choice)
                XCTFail("没有收藏时应给出提示。")
            } catch ProfileQuickChoice.Issue.empty {}
        }
        try shelf.fill()
        for slot in [0, 6] {
            do {
                _ = try await shelf.choose(.slot(slot))
                XCTFail("只支持一至五号收藏位。")
            } catch ProfileFavorites.Issue.invalidSlot {}
        }
        shelf.busy = true
        do {
            _ = try await shelf.choose(.next)
            XCTFail("其他试用进行中。")
        } catch ProfileQuickChoice.Issue.busy {}
        XCTAssertEqual(shelf.scans, 0)
    }

    @MainActor
    func testRevalidatesSourceShelfAndBusyStateAfterScan() async throws {
        let shelf = try Shelf()
        try shelf.fill()
        do {
            _ = try await shelf.choose(.next) { shelf.source = nil }
            XCTFail("设备身份失效不能继续。")
        } catch ProfileQuickChoice.Issue.changed {}
        shelf.source = .init(selection: .factory, file: nil)
        do {
            _ = try await shelf.choose(.next) {
                shelf.source = .init(selection: .factory, file: shelf.files[0].id)
            }
            XCTFail("当前色彩配置已变化。")
        } catch ProfileQuickChoice.Issue.changed {}
        do {
            _ = try await shelf.choose(.slot(5)) { try? shelf.favorites.clear(5) }
            XCTFail("被清除的收藏不能试用。")
        } catch ProfileQuickChoice.Issue.changed {}
        do {
            _ = try await shelf.choose(.previous) { shelf.busy = true }
            XCTFail("枚举期间开始了另一项试用。")
        } catch ProfileQuickChoice.Issue.busy {}
        XCTAssertEqual(shelf.scans, 4)
    }

    func testDeadlineAndDisplayIdentityLimitConfirmation() throws {
        let shelf = try Shelf()
        let start = ContinuousClock.now
        let end = start.advanced(by: .seconds(ProfileTrial.duration))
        XCTAssertEqual(ProfileTrial.duration, 15)
        let current = ProfileSelection.custom(shelf.files[0].id)
        let trial = ProfileTrial(original: .factory, candidate: current, deadline: end)
        XCTAssertEqual(trial.decision(keep: true, sameScreen: true, current: current, at: start), .leave)
        XCTAssertEqual(trial.decision(keep: true, sameScreen: true, current: current, at: end), .restore(.factory))
        XCTAssertEqual(trial.decision(keep: true, sameScreen: false, current: current, at: start), .restore(.factory))
        XCTAssertEqual(trial.decision(keep: false, sameScreen: true, current: current, at: start), .restore(.factory))
    }

    func testRollbackRespectsOtherApplicationsAndMissingFiles() throws {
        let shelf = try Shelf()
        let original = ProfileSelection.custom(shelf.files[0].id)
        let active = ProfileSelection.custom(shelf.files[1].id)
        let other = ProfileSelection.custom(shelf.files[2].id)
        let trial = ProfileTrial(original: original, candidate: active, deadline: .now)
        XCTAssertEqual(trial.decision(keep: false, sameScreen: true, current: other), .leave)
        XCTAssertEqual(trial.decision(keep: false, sameScreen: true, current: nil), .unknown)
        XCTAssertEqual(trial.decision(keep: false, sameScreen: true, current: active), .restore(original))
        try FileManager.default.removeItem(at: shelf.files[0].id)
        XCTAssertEqual(trial.decision(keep: false, sameScreen: true, current: active), .restore(.factory))
    }
}
