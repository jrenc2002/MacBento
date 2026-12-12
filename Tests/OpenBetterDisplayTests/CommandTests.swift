/**
 * [INPUT]: 构造脚本、全局与单屏命令、显示器快照、硬件读数和 JSON-RPC 请求。
 * [OUTPUT]: 验证筛选、格式、目标唯一性、写入边界、百分比换算和 MCP 只读约束。
 * [POS]: Commands 回归。模拟失效编号与系统仍保留的内建屏，测试不改动硬件。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import OpenBetterDisplay

final class CommandTests: XCTestCase {
    @MainActor
    func testRemovedDisplayIsNotReportedAsConnected() async throws {
        let mode = DisplayMode(width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, milliHz: 60_000)
        let removed = DisplayInfo(id: .max, uuid: "removed", name: "Removed", builtIn: false, primary: false,
                                  current: mode, modes: [mode])
        let state = try await DisplayProperty.connected.read(removed)
        XCTAssertEqual(state, "off")
    }

    @MainActor
    func testMissingPanelKeepsIdentityButDoesNotReportStaleSettings() async throws {
        let panel = try XCTUnwrap(BuiltInRecovery(id: .max, uuid: "Panel", builtIn: 1,
                                                 online: 0, mirrored: 0, closed: false, canEnable: true))
        let request = try XCTUnwrap(DisplayRequest(["get", "-uuid=panel", "-name", "-connected"]))
        let answer = try await request.read(desktops: [], panel: panel)
        XCTAssertEqual(answer, "内建显示屏,off")
        let inventory = try XCTUnwrap(DisplayRequest(["get", "-identifiers"]))
        let json = try await inventory.read(desktops: [], panel: panel)
        let device = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
        XCTAssertEqual(device?["UUID"] as? String, "Panel")
        for key in ["resolution", "brightness", "hdr", "osEDID"] {
            let unsupported = try XCTUnwrap(DisplayRequest(["get", "-uuid=panel", "-" + key]))
            do {
                _ = try await unsupported.read(desktops: [], panel: panel)
                XCTFail("离线内建屏不能提供 " + key)
            } catch let error as HardwareError {
                XCTAssertEqual(error, .noDevice)
            }
        }
        XCTAssertThrowsError(try DisplayTarget.secondary.matching([CommandDisplay(panel)]))
    }

    func testPointerAndHardwareSelectors() {
        XCTAssertEqual(DisplayRequest(["get", "-displayWithMouse", "-connected"])?.target, .mouse)
        XCTAssertEqual(DisplayRequest(["get", "-vendor=1552", "-osEDID"])?.target, .vendor(1552))
        XCTAssertEqual(DisplayRequest(["get", "-model=77", "-displayID"])?.target, .model(77))
        XCTAssertEqual(DisplayRequest(["get", "-serial=12", "-name"])?.target, .serial(12))
        XCTAssertNil(DisplayRequest(["set", "-serial=0", "-brightness=0.5"]))
        XCTAssertNil(DisplayRequest(["get", "-vendor=-1", "-name"]))
    }

    func testGlobalColorCommandsDoNotAcceptDeviceTargets() throws {
        XCTAssertEqual(CommandAction(["get", "-nightShift", "-nightShiftValue", "-trueTone"]),
                       .systemColor(.read([.night, .warmth, .tone])))
        XCTAssertEqual(CommandAction(["toggle", "-trueTone"]), .systemColor(.toggle(.tone)))
        XCTAssertEqual(CommandAction(["set", "-nightShiftValue=25%"]), .systemColor(.write(.warmth, 0.25)))
        XCTAssertEqual(CommandAction(["set", "-nightShift=off"]), .systemColor(.write(.night, 0)))
        XCTAssertNil(CommandAction(["set", "-displayID=1", "-nightShift=on"]))
        XCTAssertNil(CommandAction(["set", "-trueTone=on", "-nightShift=off"]))
        XCTAssertNil(CommandAction(["toggle", "-nightShiftValue"]))
        XCTAssertNil(CommandAction(["set", "-nightShiftValue=nan"]))
        XCTAssertNil(CommandAction(["set", "-nightShiftValue=101%"]))
        let state = SystemColor.Snapshot(warmth: 0.5, trueTone: false)
        XCTAssertThrowsError(try SystemColorCommand.Key.night.value(state))
        XCTAssertEqual(try SystemColorCommand.Key.warmth.value(state), "0.5")
        XCTAssertEqual(try SystemColorCommand.Key.tone.value(state), "off")
    }

    func testAppleReadingsPreserveUnitsAndUnknownState() throws {
        let report = AppleBrightnessReport(brightness: 0.6, linearBrightness: nil, autoBrightness: true,
                                           writable: true, state: ["NitsPhysical": 322.5], ambient: nil)
        let keys = try XCTUnwrap(DisplayRequest(["get", "-autoBrightness", "-brightnessNits", "-ambientLight"]))
        XCTAssertEqual(keys.properties, [.apple(.auto), .apple(.nits), .apple(.ambient)])
        XCTAssertEqual(try DisplayProperty.AppleMetric.auto.value(report), "on")
        XCTAssertEqual(try DisplayProperty.AppleMetric.nits.value(report), "322.5")
        XCTAssertThrowsError(try DisplayProperty.AppleMetric.ambient.value(report))
        let encoded = try DisplayProperty.AppleMetric.report.value(report)
        XCTAssertEqual(try JSONDecoder().decode(AppleBrightnessReport.self, from: Data(encoded.utf8)), report)
        XCTAssertEqual(DisplayRequest(["set", "-displayID=1", "-autoBrightness=off"])?.write, .autoBrightness(false))
        XCTAssertNil(DisplayRequest(["set", "-autoBrightness=off"]))
        XCTAssertNil(DisplayRequest(["set", "-displayID=1", "-autoBrightness=2"]))
    }

    func testResolutionQuery() {
        XCTAssertEqual(CommandAction(["--cli", "resolution"]), .resolution)
        XCTAssertEqual(CommandAction(["get", "-resolution"]), .resolution)
        XCTAssertNil(CommandAction(["get", "-resolution", "invalid"]))
    }

    func testPropertyQueriesPreserveOrderAndSupportDoubleHyphens() throws {
        let args = ["get", "--displayWithMainStatus", "-resolution", "-hiDPI", "--refreshRate", "-identifier=name"]
        let request = try XCTUnwrap(DisplayRequest(args))
        XCTAssertEqual(request.target, .main)
        XCTAssertEqual(request.properties, [.resolution, .hiDPI, .rate, .name])
        XCTAssertEqual(CommandAction(args), CommandAction(["--cli", "read", "main", "resolution", "hiDPI", "refreshRate", "name"]))
        XCTAssertEqual(DisplayRequest(["get", "-identifiers"])?.target, .all)
        XCTAssertEqual(DisplayRequest(["get", "-displayID=2", "-hdr"])?.target, .id(2))
        XCTAssertEqual(DisplayRequest(["get", "-ddc", "-vcp=0x10"])?.properties, [.ddc(16)])
        XCTAssertEqual(DisplayRequest(["get", "-vcp=98", "-ddc"])?.properties, [.ddc(98)])
        XCTAssertNil(DisplayRequest(["get", "-ddc"]))
        XCTAssertNil(DisplayRequest(["get", "-hardwareFactoryReset"]))
        XCTAssertNil(DisplayRequest(["get", "-resolution", "-displayID=1", "-name=Test"]))
    }

    func testWriteSyntaxRequiresSingleTargetAndHardwareValue() {
        XCTAssertEqual(DisplayRequest(["set", "-name=Desk", "-brightness=75%"])?.write, .level(.brightness, 0.75))
        XCTAssertEqual(DisplayRequest(["set", "-UUID=ABCD", "-hardwareContrast", "-value=0.1"])?.write,
                       .level(.contrast, 0.1))
        XCTAssertEqual(DisplayRequest(["set", "-displayID=3", "-mute=off"])?.write, .mute(false))
        XCTAssertEqual(DisplayRequest(["set", "-displayWithMainStatus", "-changeInputSource=15"])?.write, .input(15))
        for option in ["-brightness=80", "-volume=101%", "-hardwareContrast=-1%", "-volume=nan", "-mute=true",
                       "-input=0", "-resolution=1280x720", "-hdr=on", "-connected=off", "-ddc=16"] {
            XCTAssertNil(CommandAction(["set", "-displayID=2", option]))
        }
        XCTAssertNil(CommandAction(["set", "-brightness=0.8"]))
        XCTAssertNil(CommandAction(["set", "-displayID=2", "-volume=25%", "-mute=off"]))
        XCTAssertNil(CommandAction(["set", "-displayID=2", "-brightness=50%", "-value=1"]))
    }

    @MainActor
    func testTargetSelectionAndPlainText() async throws {
        let mode = DisplayMode(width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, milliHz: 59_940)
        let first = DisplayInfo(id: 2, uuid: "ABC", name: "Desk", builtIn: false, primary: true,
                                current: mode, modes: [mode])
        let second = DisplayInfo(id: 3, uuid: "DEF", name: "Desk", builtIn: false, primary: false,
                                 current: mode, modes: [mode])
        let screens = [first, second]
        XCTAssertEqual(try DisplayTarget.name("Desk").select(screens).count, 2)
        XCTAssertThrowsError(try DisplayTarget.contains("desk").select(screens, requireUnique: true))
        XCTAssertEqual(try DisplayTarget.main.select(screens).first?.id, 2)
        XCTAssertEqual(try DisplayTarget.uuid("def").select(screens).first?.id, 3)
        let fields: [DisplayProperty] = [.resolution, .pixels, .hiDPI, .rate, .name, .main]
        var answer = [String]()
        for field in fields { answer.append(try await field.read(first)) }
        XCTAssertEqual(answer, ["1280x720", "2560x1440", "on", "59.94Hz", "Desk", "on"])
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
