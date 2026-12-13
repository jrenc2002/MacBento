/**
 * [INPUT]: 注入模拟桌面、合盖读数、设备写入和重新枚举。
 * [OUTPUT]: 验证只读渲染位深、按列表编号读写、编号漂移保护、只读主屏的快照范围、JSON 格式、重复键拒绝、逐项结果和组合写入的设备锁定。
 * [POS]: Commands 离线回归。只用内存中的屏幕与读写记录，不触碰真实设备。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
import IOKit.graphics
@testable import MacBento

final class JSONCommandTests: XCTestCase {
    private func screen(_ id: UInt32 = 1, uuid: String = "one") -> DisplayInfo {
        let mode = DisplayMode(width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, milliHz: 60_000)
        return DisplayInfo(id: id, uuid: uuid, name: "A=B,屏", builtIn: false, primary: id == 1,
                           current: mode, modes: [mode])
    }

    private func json(_ text: String) -> [String] { ["json", "-request=" + text] }

    @MainActor private func results(_ response: JSONReply) throws -> [[String: Any]] {
        let decoded = try XCTUnwrap(try JSONSerialization.jsonObject(with: response.data) as? [String: Any])
        XCTAssertEqual(decoded["schemaVersion"] as? Int, 1)
        return try XCTUnwrap(decoded["results"] as? [[String: Any]])
    }

    @MainActor func testDepthIsReadOnlyAndUsesNumericJSON() async throws {
        let args = ["get", "-displayWithMainStatus", "-colorDepth"]
        let request = try XCTUnwrap(DisplayRequest(args))
        XCTAssertFalse(request.catalogQuery.includeModes)
        XCTAssertNil(DisplayRequest(["set", "-displayWithMainStatus", "-colorDepth=8"]))
        XCTAssertTrue(request.catalogQuery.inspectModes)
        let active = screen().current
        let ten = ModeInspection(flags: UInt32(kDisplayModeDefaultFlag), encoding: kIO30BitDirectPixels)
        let snapshot = DisplayInfo(id: 1, uuid: "one", name: "测试", builtIn: true, primary: true,
                                   current: active, modes: [active], inspections: [active: ten])
        let text = try await request.read(desktops: [snapshot], panel: nil)
        XCTAssertEqual(text, "10")
        let reply = await JSONCommand.respond(args + ["-json"], screens: { _ in [snapshot] })
        XCTAssertTrue(reply.success)
        XCTAssertEqual(try results(reply).first?["value"] as? Int, 10)
        let listing = try XCTUnwrap(DisplayRequest(["get", "-displayModeList"]))
        XCTAssertFalse(listing.catalogQuery.inspectModes)
        let detail = await JSONCommand.respond(["get", "-displayModeList", "-json"], screens: { query in
            XCTAssertTrue(query.inspectModes)
            return [snapshot]
        })
        let rows = try XCTUnwrap(try results(detail).first?["value"] as? [[String: Any]])
        XCTAssertEqual(rows.first?["colorDepth"] as? Int, 10)
        XCTAssertEqual(rows.first?["default"] as? Bool, true)
        XCTAssertEqual(rows.first?["native"] as? Bool, false)
        let missing = await JSONCommand.respond(args + ["-json"], screens: { _ in [self.screen()] })
        XCTAssertFalse(missing.success)
        XCTAssertNil(try results(missing).first?["value"])
    }

    @MainActor func testModeNumberUsesListIndicesAndNumericJSON() async throws {
        let first = DisplayMode(width: 960, height: 600, pixelWidth: 1920, pixelHeight: 1200, milliHz: 60_000)
        let active = screen().current
        let last = DisplayMode(width: 1440, height: 900, pixelWidth: 2880, pixelHeight: 1800, milliHz: 0)
        var current = active
        let snapshot = { DisplayInfo(id: 1, uuid: "one", name: "测试", builtIn: false, primary: true,
                                     current: current, modes: [first, active, last]) }
        let text = try XCTUnwrap(DisplayRequest(["get", "-displayModeNumber"]))
        XCTAssertTrue(text.catalogQuery.includeModes)
        let value = try await text.read(desktops: [snapshot()], panel: nil)
        XCTAssertEqual(value, "1")
        let reply = await JSONCommand.respond(["get", "-displayModeNumber", "-displayModeList", "-json"],
                                              screens: { _ in [snapshot()] })
        let list = try results(reply)
        XCTAssertEqual(list.first?["value"] as? Int, 1)
        let modes = try XCTUnwrap(list.last?["value"] as? [[String: Any]])
        XCTAssertEqual(modes.filter { $0["current"] as? Bool == true }.first?["modeNumber"] as? Int, 1)
        let args = json(#"{"commands":["set","get"],"parameters":{"displayWithMainStatus":null,"displayModeNumber":"2"}}"#)
        var writes = 0
        let changed = await JSONCommand.respond(args, screens: { query in
            XCTAssertTrue(query.includeModes)
            XCTAssertFalse(query.mainOnly)
            return [snapshot()]
        }, write: { change, display in
            guard case let .mode(command) = change else { return XCTFail("必须走模式试用校验") }
            try command.apply(to: display, available: [last, first, last], matches: { true },
                              read: { current }, write: { current = $0; writes += 1; return true })
        })
        XCTAssertTrue(changed.success)
        XCTAssertEqual(writes, 1)
        XCTAssertEqual(current, last)
        let entries = try results(changed)
        XCTAssertEqual(entries.first?["requestedValue"] as? Int, 2)
        XCTAssertEqual(entries.last?["value"] as? Int, 2)
    }

    func testModeNumberRejectsUnknownMixedOrShiftedRows() throws {
        let prefix = ["set", "-displayWithMainStatus"]
        for n in ["-1", "+0", "0.5", "", "０", "99999999999999999999"] {
            XCTAssertNil(DisplayRequest(prefix + ["-displayModeNumber=" + n]))
        }
        XCTAssertNil(DisplayRequest(["set", "-displayModeNumber=0"]))
        for other in ["-resolution=1280x720", "-hiDPI=on", "-refreshRate=60Hz", "-displayModeNumber=1"] {
            XCTAssertNil(DisplayRequest(prefix + ["-displayModeNumber=0", other]))
        }
        let extra = DisplayMode(width: 800, height: 600, pixelWidth: 800, pixelHeight: 600, milliHz: 60_000)
        for n in [0, 1] {
            let cmd = try XCTUnwrap(ModeCommand([("displaymodenumber", String(n))]))
            let panel = screen()
            XCTAssertThrowsError(try cmd.apply(to: panel, available: [extra, panel.current],
                                                matches: { true }, read: { panel.current },
                                                write: { _ in XCTFail("编号已变，禁止写入"); return false }))
        }
    }

    @MainActor func testOnlyUnqualifiedMainReadsSkipOtherDesktops() async throws {
        let cases: [([String], Bool, Bool)] = [
            (["get", "-resolution", "-json"], true, false),
            (json(#"{"commands":["get"],"parameters":{"displayWithMainStatus":null,"displayModeList":null}}"#), true, true),
            (["get", "-displayWithMainStatus", "-builtIn=off", "-resolution", "-json"], false, false),
            (["get", "-displayID=1", "-displayModeList", "-json"], false, true)
        ]
        for (args, mainOnly, modes) in cases {
            var requests = 0
            let reply = await JSONCommand.respond(args, screens: { query in
                requests += 1
                XCTAssertEqual(query.mainOnly, mainOnly)
                XCTAssertEqual(query.includeModes, modes)
                return [self.screen()]
            })
            XCTAssertTrue(reply.success)
            XCTAssertEqual(requests, 1)
            let item = try XCTUnwrap(try results(reply).first)
            let target = try XCTUnwrap(item["target"] as? [String: Any])
            XCTAssertEqual(target["name"] as? String, "A=B,屏")
            XCTAssertEqual(target["UUID"] as? String, "one")
            XCTAssertEqual(target["displayID"] as? Int, 1)
        }
    }

    @MainActor func testDeviceTargetNameEqualsSignOrderAndRequestID() async throws {
        let args = json(#"{"commands":["get"],"requestID":"Q","parameters":{"name":"A=B,屏","resolution":null,"hiDPI":null,"displayID":null,"json":null}}"#)
        let reply = await JSONCommand.respond(args, screens: { _ in [self.screen()] })
        XCTAssertTrue(reply.success)
        let items = try results(reply)
        XCTAssertEqual(items.compactMap { $0["feature"] as? String }, ["resolution", "hiDPI", "displayID"])
        XCTAssertEqual(items[0]["value"] as? String, "1280x720")
        XCTAssertEqual(items[1]["value"] as? Bool, true)
        XCTAssertEqual(items[2]["value"] as? Int, 1)
        XCTAssertEqual((items[0]["target"] as? [String: Any])?["UUID"] as? String, "one")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: reply.data) as? [String: Any])
        XCTAssertEqual(body["requestID"] as? String, "Q")
        XCTAssertEqual((body["legacy"] as? [String: Any])?["payload"] as? String, "1280x720,on,1")
    }

    @MainActor func testBareFlagProducesSameModeListAsJSONCommand() async throws {
        let args = ["get", "-displayWithMainStatus", "-displayModeList", "--json"]
        XCTAssertFalse(JSONCommand.handles(["get", "-resolution"]))
        XCTAssertTrue(JSONCommand.handles(args))
        XCTAssertTrue(JSONCommand.handles(["--cli","json","--request={}"]))
        let a = await JSONCommand.respond(args, screens: { _ in [self.screen()] })
        let b = await JSONCommand.respond(json(#"{"commands":["get"],"parameters":{"displayWithMainStatus":null,"displayModeList":null}}"#),
                                          screens: { _ in [self.screen()] })
        XCTAssertEqual(a.data, b.data)
        let items = try results(a)
        let modes = try XCTUnwrap(items.first?["value"] as? [[String: Any]])
        XCTAssertEqual(modes[0]["current"] as? Bool, true)
        XCTAssertNil(modes[0]["colorDepth"])
        XCTAssertEqual(modes[0]["width"] as? Int, 1280)
        XCTAssertEqual(modes[0]["hiDPI"] as? Bool, true)
    }

    @MainActor func testInvalidRequestsNeverInspectOrChangeHardware() async throws {
        let body = #"{"commands":["set"],"parameters":{"displayID":"1","brightness":"35%"}}"#
        let bad = [
            json(body) + ["-displayID=2"], json(body) + ["--request=" + body],
            json(#"{"commands":["set"],"commands":["get"],"parameters":{"displayID":"1","brightness":"0.5"}}"#),
            json(#"{"commands":["set"],"parameters":{"displayID":"1","display\u0049D":"2","brightness":"0.5"}}"#),
            json(#"{"commands":["set"],"parameters":{"displayID":"1","Brightness":"0.6","brightness":"0.5"}}"#),
            json(#"{"commands":["set"],"parameters":{"displayID":"1","brightness":0.5}}"#),
            json(#"{"commands":["set"],"parameters":{"displayID":"1","brightness":"0.5","json":""}}"#),
            json(#"{"commands":["set","set"],"parameters":{"displayID":"1","brightness":"0.5"}}"#),
            json(#"{"commands":["set","get","toggle"],"parameters":{"displayID":"1","brightness":"0.5"}}"#),
            json(#"{"commands":["json"],"parameters":{"request":"{}"}}"#),
            json(#"{"commands":["set"],"parameters":{"-displayID":"1","brightness":"0.5"}}"#),
            json(#"{"commands":["set"],"parameters":{"displayID=1":null,"brightness":"0.5"}}"#),
            json(#"{"commands":["set"],"parameters":{"brightness":"0.5"}}"#),
            json(#"{"commands":["set"],"parameters":{"displayID":"1","brightness":"0.5","mute":"off"}}"#),
            json(body + "[]"), json(String(body.dropLast())), json(body.replacingOccurrences(of: "}}", with: ",}}")),
            ["set", "-displayID=1", "-brightness=0.5", "-json", "--json"],
            ["get", "-json=on", "-resolution"], ["-json"]
        ]
        for arguments in bad {
            let reply = await JSONCommand.respond(arguments, screens: { _ in XCTFail("不应选屏"); return [] },
                                                   write: { _, _ in XCTFail("不应写入") })
            XCTAssertFalse(reply.success, "\(arguments)")
            XCTAssertTrue(try results(reply).isEmpty)
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: reply.data) as? [String: Any])
            XCTAssertEqual((body["summary"] as? [String: Any])?["outcome"] as? String, "notRun")
            XCTAssertNotNil(body["issue"])
        }
    }

    @MainActor func testSetThenGetSubmitsOnceAndReadsSameScreen() async throws {
        var writes = [DisplayWrite]()
        var reads = 0
        let args = json(#"{"commands":["set","get"],"parameters":{"displayWithMainStatus":null,"brightness":"35%"}}"#)
        let reply = await JSONCommand.respond(args, screens: { query in
            XCTAssertFalse(query.mainOnly, "写入和读回均应覆盖全部桌面")
            return [self.screen()]
        }, write: { change, screen in
            writes.append(change)
            XCTAssertEqual(screen.uuid, "one")
        }, read: { property, device, _ in
            XCTAssertEqual(property, .level(.brightness))
            XCTAssertEqual(device.endpoint.uuid, "one")
            reads += 1
            return "0.34"
        })
        XCTAssertEqual(writes, [.level(.brightness, 0.35)])
        XCTAssertEqual(reads, 1)
        let items = try results(reply)
        XCTAssertEqual(items.compactMap { $0["operation"] as? String }, ["set", "get"])
        XCTAssertEqual(items[0]["requestedValue"] as? Double, 0.35)
        XCTAssertEqual(items[1]["value"] as? Double, 0.34)
        XCTAssertTrue(reply.success)
    }

    @MainActor func testAmbiguityAndReplacementNeverRedirectWritesOrReadback() async throws {
        let args = ["set", "get", "-name=A=B,屏", "-volume=12%", "-json"]
        let original = screen()
        var screens = [original, screen(2, uuid: "two")]
        var changes = 0
        for _ in 0..<2 {
            let reply = await JSONCommand.respond(args, screens: { _ in screens }, write: { _, _ in
                changes += 1
                screens = [self.screen(1, uuid: "replacement")]
            }, read: { _, _, _ in XCTFail("不得改读同名设备"); return "1" })
            XCTAssertFalse(reply.success)
            XCTAssertTrue(try results(reply).contains { $0["status"] as? String == "failed" })
            screens = [original]
        }
        XCTAssertEqual(changes, 1)
    }

    @MainActor func testPartialReadPreservesSuccessfulFieldsAndFailureIssue() async throws {
        let args = ["get", "-name", "-hdr", "-ddc", "-vcp=0x10", "-json"]
        let reply = await JSONCommand.respond(args, screens: { _ in [self.screen()] }, read: { property, _, _ in
            if property == .hdr { throw HardwareError.unsupported }
            return property == .name ? "A=B,屏" : "75"
        })
        XCTAssertFalse(reply.success)
        let items = try results(reply)
        XCTAssertEqual(items.compactMap { $0["status"] as? String }, ["succeeded", "failed", "succeeded"])
        XCTAssertEqual(items[0]["value"] as? String, "A=B,屏")
        XCTAssertNotNil(items[1]["issue"])
        XCTAssertEqual((items[2]["qualifiers"] as? [String: Int])?["vcp"], 16)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: reply.data) as? [String: Any])
        XCTAssertEqual((body["summary"] as? [String: Any])?["outcome"] as? String, "partiallySucceeded")
    }

    @MainActor func testMissingTargetReportsEachFeatureWithoutListingSelectors() async throws {
        let args = ["get", "-resolution", "-hiDPI", "-displayID=2", "-json"]
        let reply = await JSONCommand.respond(args, screens: { _ in [self.screen()] })
        XCTAssertFalse(reply.success)
        let items = try results(reply)
        XCTAssertEqual(items.compactMap { $0["feature"] as? String }, ["resolution", "hiDPI"])
        XCTAssertTrue(items.allSatisfy { $0["status"] as? String == "failed" })
    }

    @MainActor func testRangesAndLegacyBoundaryQueries() async throws {
        let args = ["get", "-volume", "-min=10", "-max=110", "-json"]
        let reply = await JSONCommand.respond(args, screens: { _ in [self.screen()] }, read: { _, _, scale in
            scale.output(fraction: 0.25)
        })
        let items = try results(reply)
        XCTAssertEqual(items[0]["min"] as? Double, 10)
        XCTAssertEqual(items[0]["max"] as? Double, 110)
        XCTAssertEqual(items[0]["value"] as? Double, 35)
        let limits = await JSONCommand.respond(["get", "-volume", "-max", "-min", "-json"],
                                               screens: { _ in [self.screen()] }, read: { _, _, scale in
            scale.output(fraction: 0.25)
        })
        XCTAssertTrue(try results(limits).first?["value"] is NSNull)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: limits.data) as? [String: Any])
        XCTAssertEqual((body["legacy"] as? [String: Any])?["payload"] as? String, "0,1")
    }

    @MainActor func testWriteFailureSkipsReadbackAndRetainsRequestAlias() async throws {
        let args = json(#"{"uuid":"a\u003Db\"c","commands":["set","get"],"parameters":{"displayID":"1","mute":"off"}}"#)
        let reply = await JSONCommand.respond(args, screens: { _ in [self.screen()] }, write: { change, _ in
            XCTAssertEqual(change, .mute(false))
            throw HardwareError.writeFailed
        }, read: { _, _, _ in XCTFail("写入失败后不应回读"); return "off" })
        XCTAssertFalse(reply.success)
        let items = try results(reply)
        XCTAssertEqual(items.compactMap { $0["status"] as? String }, ["failed", "skipped"])
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: reply.data) as? [String: Any])
        XCTAssertEqual(body["requestID"] as? String, "a=b\"c")
    }
}
