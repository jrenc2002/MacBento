/**
 * [INPUT]: 模拟组偏好、屏幕编号、设备 UUID 和主屏标记。
 * [OUTPUT]: 验证旧组默认值、逐项来源与接收范围、主屏条件、重叠组和身份冲突。
 * [POS]: Groups 纯值层回归。只用内存中的 JSON 和屏幕快照，不读写设备或偏好。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class GroupRoutingTests: XCTestCase {
    private let online: Set<String> = ["a", "b", "c"]

    private func decodedGroup(routes: String = "") throws -> DisplayGroup {
        let json = """
        {"id":"BD142D38-E67B-4D9A-87C5-41D85792BB90","name":"办公",
         "members":{"a":"A","b":"B","c":"C"},"source":"a","enabled":true,
         "requireAll":false,"controls":["dimming","volume","tone"]\(routes)}
        """
        return try JSONDecoder().decode(DisplayGroup.self, from: Data(json.utf8))
    }

    func testLegacyGroupKeepsItsDefaultSource() throws {
        let group = try decodedGroup()
        XCTAssertEqual(DisplayGroup.targets([group], from: "a", control: .volume, online: online), online)
        XCTAssertEqual(DisplayGroup.targets([group], from: "b", control: .volume, online: online), ["b"])
    }

    func testEachControlCanOverrideTheGroupWithoutChangingOtherControls() throws {
        let group = try decodedGroup(routes: """
        ,"routes":{"volume":{"sources":["b","c"],"receivers":["a"],"primaryOnly":false},
                   "tone":{"sources":["a"],"receivers":["c"],"primaryOnly":false}}
        """)
        XCTAssertEqual(DisplayGroup.targets([group], from: "a", control: .dimming, online: online), online)
        XCTAssertEqual(DisplayGroup.targets([group], from: "a", control: .volume, online: online), ["a"])
        XCTAssertEqual(DisplayGroup.targets([group], from: "b", control: .volume, online: online), ["b", "a"])
        XCTAssertEqual(DisplayGroup.targets([group], from: "c", control: .volume, online: online), ["c", "a"])
        XCTAssertEqual(DisplayGroup.targets([group], from: "a", control: .tone, online: online), ["a", "c"])
    }
    func testMainDisplayIsAnAdditionalConditionEvenWhenGroupSourceIsOffline() throws {
        var group = try decodedGroup()
        group[route: .volume] = .init(sources: ["b"], receivers: ["c"], primaryOnly: true)
        let connected: Set<String> = ["b", "c"]
        func targets(_ primary: String?) -> Set<String> {
            DisplayGroup.targets([group], from: "b", control: .volume, online: connected, primary: primary)
        }
        XCTAssertEqual(targets(nil), ["b"])
        XCTAssertEqual(targets("c"), ["b"])
        XCTAssertFalse(group.active(online: connected, primary: "c"))
        XCTAssertEqual(targets("b"), connected)
        XCTAssertTrue(group.active(online: connected, primary: "b"))
        XCTAssertEqual(DisplayGroup.targets([group], from: "c", control: .volume,
                                            online: connected, primary: "c"), ["c"])
        group.requireAll = true
        XCTAssertEqual(targets("b"), ["b"])
        group.requireAll = false
        group.enabled = false
        XCTAssertEqual(targets("b"), ["b"])
    }

    func testRemovingMembersDoesNotBroadenOrReviveRules() throws {
        var group = try decodedGroup()
        group[route: .volume] = .init(sources: ["b"], receivers: ["a", "c"])
        group.controls.remove(.volume)
        group.setMember("c", name: nil)
        group.setMember("c", name: "C")
        XCTAssertEqual(DisplayGroup.targets([group], from: "b", control: .volume, online: online), ["b"])
        group.controls.insert(.volume)
        XCTAssertEqual(DisplayGroup.targets([group], from: "b", control: .volume, online: online), ["a", "b"])
        group.setMember("b", name: nil)
        group.setMember("b", name: "B")
        XCTAssertEqual(DisplayGroup.targets([group], from: "a", control: .volume, online: online), ["a"])
        XCTAssertEqual(DisplayGroup.targets([group], from: "b", control: .volume, online: online), ["b"])
        let saved = try JSONEncoder().encode(group)
        XCTAssertEqual(try JSONDecoder().decode(DisplayGroup.self, from: saved), group)
        group[route: .volume] = nil
        XCTAssertEqual(group, try decodedGroup())
    }

    func testEmptyStaleAndSelfOnlySelectionsNeverSend() throws {
        var group = try decodedGroup()
        group.controls = [.tone]
        for receivers: Set<String> in [[], ["outside"], ["a"]] {
            group[route: .tone] = .init(sources: ["a", "outside"], receivers: receivers)
            let connected = online.union(["outside"])
            XCTAssertFalse(group.active(online: connected))
            XCTAssertEqual(DisplayGroup.targets([group], from: "a", control: .tone, online: connected), ["a"])
            XCTAssertEqual(DisplayGroup.targets([group], from: "outside", control: .tone,
                                                online: connected), ["outside"])
        }
    }

    private func screen(_ id: DisplayInfo.ID, _ uuid: String, primary: Bool = false) -> DisplayInfo {
        let mode = DisplayMode(width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, milliHz: 60000)
        return DisplayInfo(id: id, uuid: uuid, name: uuid, builtIn: false, primary: primary,
                           current: mode, modes: [mode])
    }

    func testOnlyUniqueDirectMembersReceiveOnceInScreenOrder() throws {
        var group = try decodedGroup()
        group[route: .volume] = .init(sources: ["b"], receivers: ["a", "b", "c"], primaryOnly: true)
        var second = DisplayGroup(name: "BC", members: ["b": "B", "c": "C"])
        var third = DisplayGroup(name: "CD", members: ["c": "C", "d": "D"])
        second.controls = [.volume]
        third.controls = [.volume]
        let screens = [screen(1, "a"), screen(2, "b", primary: true), screen(3, "c"), screen(4, "d")]
        func ids(_ screens: [DisplayInfo], groups: [DisplayGroup]) -> [DisplayInfo.ID] {
            GroupDisplays(screens).members(for: 2, control: .volume, groups: groups).map(\.id)
        }
        XCTAssertEqual(ids(screens, groups: [group, second, third]), [2, 1, 3])
        XCTAssertEqual(ids(screens + [screen(5, "a")], groups: [group]), [2, 3])
        XCTAssertEqual(ids(screens + [screen(5, "b")], groups: [group, second]), [2])
        XCTAssertEqual(ids(screens + [screen(2, "other")], groups: [group]), [])
        XCTAssertEqual(ids(screens + [screen(5, "e", primary: true)], groups: [group]), [2])
        group.requireAll = true
        XCTAssertEqual(ids(screens + [screen(5, "a")], groups: [group]), [2])
    }
}
