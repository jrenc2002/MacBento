/**
 * [INPUT]: 使用接收机和电视的离线响应样例。
 * [OUTPUT]: 验证地址边界、主区能力、设备拒绝和写入命令，不发出网络请求。
 * [POS]: 保护 Network 的协议边界，避免将电视和接收机的音量范围混用。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import OpenBetterDisplay

final class NetworkTests: XCTestCase {
    private let features = Data("""
    {"response_code":0,"zone":[{"id":"zone2"},{"id":"main",
    "func_list":["volume","mute","power"],"input_list":["hdmi2","hdmi1"],
    "range_step":[{"id":"volume","min":0,"max":194,"step":2},
    {"id":"actual_volume_db","min":-80.5,"max":16.5,"step":0.5}]}]}
    """.utf8)

    func testDeviceAddress() throws {
        for host in ["172.16.0.1", "172.31.0.20", "10.0.2.9", "192.168.2.3"] {
            XCTAssertEqual(try Receiver(host: host, kind: .musicCast).host, host)
        }
        for host in ["172.32.0.1", "10.0.03.2", "8.8.8.8", "10.0.0.2:9000", "10.0.0.1@example.com"] {
            XCTAssertThrowsError(try Receiver(host: host, kind: .jointSpace))
        }
    }

    func testMusicCastVolumeAndSources() throws {
        let receiver = try Receiver(host: "10.0.0.4", kind: .musicCast)
        let status = Data(#"{"response_code":0,"mute":false,"volume":40,"max_volume":60,"power":"on"}"#.utf8)
        let state = try receiver.decode(status, features: features)
        XCTAssertEqual(state.volume?.range, 0...60)
        XCTAssertEqual(state.choices, ["hdmi1", "hdmi2"])
        XCTAssertThrowsError(try receiver.writeRequest(.volume(62), state: state))
        XCTAssertThrowsError(try receiver.writeRequest(.volume(31), state: state))
        XCTAssertThrowsError(try receiver.writeRequest(.input("hdmi3"), state: state))
        let input = try receiver.writeRequest(.input("hdmi2"), state: state)
        XCTAssertEqual(input.url?.path, "/YamahaExtendedControl/v1/main/setInput")
        XCTAssertEqual(input.url?.query, "input=hdmi2")
        XCTAssertEqual(try receiver.writeRequest(.power(false), state: state).url?.query, "power=standby")
        XCTAssertEqual(try receiver.writeRequest(.mute(true), state: state).url?.query, "enable=true")
    }

    func testDisabledAndRejectedControls() throws {
        let receiver = try Receiver(host: "10.0.0.4", kind: .musicCast)
        let status = Data(#"{"response_code":0,"mute":false,"volume":20,"disable_flags":3}"#.utf8)
        let state = try receiver.decode(status, features: features)
        XCTAssertNil(state.muted)
        XCTAssertNil(state.volume)
        XCTAssertThrowsError(try receiver.check(Data(#"{"response_code":4}"#.utf8)))
    }

    func testJointSpaceRequestOnlyChangesSelectedField() throws {
        let receiver = try Receiver(host: "192.168.1.3", kind: .jointSpace)
        let state = try receiver.decode(Data(#"{"current":11,"min":3,"max":60,"muted":true}"#.utf8))
        let change = try receiver.writeRequest(.volume(31), state: state)
        XCTAssertEqual(change.httpMethod, "POST")
        XCTAssertEqual(change.url?.absoluteString, "http://192.168.1.3:1925/1/audio/volume")
        let body = try XCTUnwrap(change.httpBody)
        XCTAssertEqual(try JSONDecoder().decode([String: Int].self, from: body), ["current": 31])
        XCTAssertThrowsError(try receiver.writeRequest(.volume(2), state: state))
        XCTAssertThrowsError(try receiver.decode(Data(#"{"current":4,"min":20,"max":0,"muted":true}"#.utf8)))
    }
}
