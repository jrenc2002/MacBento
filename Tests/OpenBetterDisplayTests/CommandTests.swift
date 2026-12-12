/**
 * [INPUT]: 构造命令参数、显示器快照、硬件读数和 JSON-RPC 请求。
 * [OUTPUT]: 验证目标唯一性、写入边界、百分比换算和 MCP 只读约束。
 * [POS]: Commands 离线回归，不读取屏幕或修改真实硬件。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import OpenBetterDisplay

final class CommandTests: XCTestCase {
    func testResolutionQuery() {
        XCTAssertEqual(CommandAction(["--cli", "resolution"]), .resolution)
        XCTAssertEqual(CommandAction(["get", "-resolution"]), .resolution)
        XCTAssertNil(CommandAction(["get", "-resolution", "invalid"]))
    }

    func testExplicitWritesOnly() {
        XCTAssertEqual(CommandAction(["--cli", "list"]), .read(.list, nil))
        XCTAssertEqual(CommandAction(["--cli", "modes", "2"]), .read(.modes, "2"))
        XCTAssertEqual(CommandAction(["--cli", "set", "2", "volume", "0"]), .write("2", .volume, 0))
        XCTAssertEqual(CommandAction(["--cli", "set", "2", "brightness", "100"]), .write("2", .brightness, 100))
        XCTAssertEqual(CommandAction(["--cli", "set", "2", "input", "17"]), .write("2", .input, 17))
        XCTAssertNil(CommandAction(["--cli", "set", "2", "input", "0"]))
        XCTAssertNil(CommandAction(["--cli", "set", "2", "contrast", "101"]))
        XCTAssertNil(CommandAction(["--cli", "set", "2", "brightness", "NaN"]))
        XCTAssertNil(CommandAction(["--mcp", "set", "2", "input", "17"]))
        XCTAssertNil(CommandAction(["--cli", "edid"]))
        XCTAssertNil(CommandAction(["--cli", "list", "2"]))
    }

    func testResolutionRequiresUniqueTarget() throws {
        let mode = DisplayMode(width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, milliHz: 60_000)
        let screen = DisplayInfo(id: 2, uuid: "ABCD", name: "Test", builtIn: false, primary: true,
                                 current: mode, modes: [mode])
        XCTAssertEqual(try DisplayQuery.resolve("abcd", in: [screen]).id, 2)
        XCTAssertEqual(try DisplayQuery.resolve("2", in: [screen]).uuid, "ABCD")
        XCTAssertThrowsError(try DisplayQuery.resolve("Test", in: [screen]))
        XCTAssertThrowsError(try DisplayQuery.resolve("ABCD", in: [screen, screen]))
    }

    func testReadingsReportPercentageAndOmitUnknown() throws {
        let snapshot = HardwareSnapshot(appleBrightness: 0.75, controls: [
            .contrast: DDCReading(current: 20, maximum: 80),
            .mute: DDCReading(current: 1, maximum: 2),
            .input: DDCReading(current: 17, maximum: 0)
        ])
        let data = try JSONEncoder().encode(DisplayQuery.Levels(snapshot))
        let result = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(result["brightness"] as? Double, 75)
        XCTAssertEqual(result["contrast"] as? Double, 25)
        XCTAssertNil(result["volume"])
        XCTAssertEqual(result["muted"] as? Bool, true)
        XCTAssertEqual(result["input"] as? Int, 17)
    }

    @MainActor
    func testMCPOnlyExposesQueriesAfterHandshake() async throws {
        let session = DisplayMCP()
        let list = Data(#"{"jsonrpc":"2.0","id":"a","method":"tools/list"}"#.utf8)
        let early = await session.reply(to: list)
        XCTAssertNotNil(early?["error"])
        let start = Data(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}"#.utf8)
        let hello = await session.reply(to: start)
        XCTAssertNotNil(hello?["result"])
        let notification = await session.reply(to: Data(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#.utf8))
        XCTAssertNil(notification)
        let reply = await session.reply(to: list)
        XCTAssertEqual(reply?["id"] as? String, "a")
        let result = try XCTUnwrap(reply?["result"] as? [String: Any])
        let tools = try XCTUnwrap(result["tools"] as? [[String: Any]])
        XCTAssertEqual(tools.compactMap { $0["name"] as? String },
                       ["list_displays", "list_modes", "get_hardware", "get_edid"])
        for params in [#"{"name":"set"}"#, #"{"name":"list_displays","arguments":{"brightness":40}}"#,
                       #"{"name":"get_edid","arguments":{}}"#] {
            let request = #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":\#(params)}"#
            let rejected = await session.reply(to: Data(request.utf8))
            XCTAssertNotNil(rejected?["error"])
        }
    }

    @MainActor
    func testMCPInvalidInputAndPing() async {
        let session = DisplayMCP()
        for input in ["{", "[]", #"{"jsonrpc":"2.0","method":"ping","id":true}"#] {
            let reply = await session.reply(to: Data(input.utf8))
            XCTAssertNotNil(reply?["error"])
        }
        let ping = await session.reply(to: Data(#"{"jsonrpc":"2.0","id":7,"method":"ping"}"#.utf8))
        XCTAssertEqual(ping?["id"] as? Int, 7)
        XCTAssertNil(ping?["error"])
    }
}
