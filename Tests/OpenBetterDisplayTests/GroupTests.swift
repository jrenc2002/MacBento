/**
 * [INPUT]: 模拟在线 UUID、显示尺寸、可用模式和旧版偏好。
 * [OUTPUT]: 验证重叠组去重、来源过滤、在线策略、旧数据兼容和界面尺寸匹配。
 * [POS]: Groups 的离线回归，不发送显示器命令。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import OpenBetterDisplay

final class GroupTests: XCTestCase {
    private let ab = DisplayGroup(name: "AB", members: ["a": "A", "b": "B"])
    private let bc = DisplayGroup(name: "BC", members: ["b": "B", "c": "C"])

    func testOverlapDoesNotPropagateOrDuplicate() {
        let both = [ab, bc]
        let all: Set<String> = ["a", "b", "c"]
        XCTAssertEqual(DisplayGroup.targets(both, from: "b", control: .dimming, online: all), all)
        XCTAssertEqual(DisplayGroup.targets(both, from: "a", control: .dimming, online: all), ["a", "b"])
        XCTAssertEqual(DisplayGroup.targets(both, from: "b", control: .backlight, online: all), ["b"])
        XCTAssertTrue(DisplayGroup.targets(both, from: "z", control: .dimming, online: all).isEmpty)
    }

    func testExplicitSourceAndPresenceRules() {
        var group = ab
        group.members["c"] = "C"
        group.source = "b"
        group.controls = [.backlight]
        let online: Set<String> = ["a","b"]
        XCTAssertEqual(DisplayGroup.targets([group], from: "b", control: .backlight, online: online), online)
        XCTAssertEqual(DisplayGroup.targets([group], from: "a", control: .backlight, online: online), ["a"])
        XCTAssertFalse(group.active(online: ["a", "c"]))
        group.requireAll = true
        XCTAssertFalse(group.active(online: online))
        XCTAssertTrue(group.active(online: ["a", "b", "c"]))
        group.enabled = false
        XCTAssertFalse(group.active(online: ["a", "b", "c"]))
    }

    func testDeletedGroupIsNotReimported() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(["a", "a", "b"], forKey: "linked")
        let old = try XCTUnwrap(DisplayGroup.load(from: defaults).first)
        XCTAssertEqual(Set(old.members.keys), ["a", "b"])
        XCTAssertEqual(old.controls, [.dimming])
        defaults.set(try JSONEncoder().encode([DisplayGroup]()), forKey: DisplayGroup.key)
        XCTAssertTrue(DisplayGroup.load(from: defaults).isEmpty)
    }

    func testMatchRespectsDensityAspectAndRetina() {
        func mode(_ width: Int, _ height: Int, scale: Int = 2) -> DisplayMode {
            DisplayMode(width: width, height: height, pixelWidth: width * scale,
                        pixelHeight: height * scale, milliHz: 60000)
        }
        let current = mode(1920, 1080)
        let expected = mode(2560, 1440)
        let target = DisplayInfo(id: 2, uuid: "b", name: "B", builtIn: false, primary: false,
                                 current: current, modes: [expected, mode(2520, 1890), mode(2520, 1418, scale: 1)])
        XCTAssertEqual(ScaleMatch.closest(reference: current, referenceMM: 480, target: target, targetMM: 630), expected)
        XCTAssertNil(ScaleMatch.closest(reference: current, referenceMM: 0, target: target, targetMM: 630))
    }
}
