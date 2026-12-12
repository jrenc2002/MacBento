/**
 * [INPUT]: 使用接收机和电视的离线响应、配对事件与遥控报文。
 * [OUTPUT]: 验证地址边界、主区能力、端口隔离和遥控命令，不发出网络请求。
 * [POS]: 保护 Network 协议边界，避免将声音范围或配对凭据用于其他设备。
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

    func testTelevisionPortsAndPairingIsolation() throws {
        for (kind, port) in [(Receiver.Kind.webOS, 3001), (.tizen, 8002)] {
            let device = try Receiver(host: "10.0.0.8", kind: kind)
            let encrypted = try TVProtocol(device: device, secure: true)
            let legacy = try TVProtocol(device: device, secure: false)
            XCTAssertNotEqual(encrypted.account, legacy.account)
            XCTAssertEqual(try encrypted.address(token: nil).scheme, "wss")
            XCTAssertEqual(try encrypted.address(token: nil).port, port)
            XCTAssertEqual(try legacy.address(token: nil).scheme, "ws")
            XCTAssertEqual(try legacy.address(token: nil).port, port - 1)
        }
        let device = try Receiver(host: "10.0.0.8", kind: .jointSpace)
        XCTAssertThrowsError(try TVProtocol(device: device, secure: true))
    }

    func testSamsungPairingAndRemoteKey() throws {
        let tv = try TVProtocol(device: Receiver(host: "10.0.0.8", kind: .tizen), secure: true)
        let url = try tv.address(token: "pair&test=1")
        let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items.first(where: { $0.name == "token" })?.value, "pair&test=1")
        XCTAssertNil(try tv.registration(token: nil))
        let paired = Data(#"{"event":"ms.channel.connect","data":{"token":"paired"}}"#.utf8)
        XCTAssertEqual(try tv.event(paired), .paired("paired"))
        XCTAssertEqual(try tv.event(Data(#"{"event":"ms.channel.unauthorized"}"#.utf8)), .rejected)
        XCTAssertTrue(try tv.frame(.louder).contains("KEY_VOLUP"))
        XCTAssertThrowsError(try tv.frame(.input("HDMI_1")))
    }

    func testWebOSPairingAndPlayback() throws {
        let tv = try TVProtocol(device: Receiver(host: "10.0.0.8", kind: .webOS), secure: true)
        XCTAssertNil(try tv.address(token: "paired").query)
        let registration = try XCTUnwrap(tv.registration(token: "paired"))
        XCTAssertTrue(registration.contains("client-key"))
        XCTAssertTrue(registration.contains("paired"))
        let paired = Data(#"{"type":"registered","payload":{"client-key":"paired"}}"#.utf8)
        XCTAssertEqual(try tv.event(paired), .paired("paired"))
        let response = Data(#"{"type":"response","payload":{"volumeStatus":{"volume":27,"muteStatus":true}}}"#.utf8)
        XCTAssertEqual(try tv.event(response), .volume(27, true))
        let legacy = Data(#"{"type":"response","payload":{"volume":21,"muted":false}}"#.utf8)
        XCTAssertEqual(try tv.event(legacy), .volume(21, false))
        let inputs = Data(#"{"type":"response","payload":{"devices":[{"id":"HDMI_1","label":"Mac"}]}}"#.utf8)
        XCTAssertEqual(try tv.event(inputs), .inputs(["HDMI_1": "Mac"]))
        XCTAssertTrue(try tv.frame(.input("HDMI_1")).contains("HDMI_1"))
        XCTAssertEqual(try tv.event(Data(#"{"type":"error","id":"pair"}"#.utf8)), .rejected)
    }

    func testCertificateErrorHidesAddressAndToken() {
        let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorServerCertificateUntrusted,
                            userInfo: [NSLocalizedDescriptionKey: "request with token=secret"])
        XCTAssertTrue(TVRemote.explain(error).contains("证书"))
        XCTAssertFalse(TVRemote.explain(error).contains("secret"))
    }
}
