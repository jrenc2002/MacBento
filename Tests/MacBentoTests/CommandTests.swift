/**
 * [INPUT]: 模拟主屏模式、缩放目标、方案文件、模式读写、合盖读数、设备快照、脚本参数与 JSON-RPC 请求。
 * [OUTPUT]: 验证主屏直读、模式列表单次读取与完整查询一致、缩放核验与导出、模式回退、合盖、余量只读、选屏、色彩、量程、主屏快照和 MCP 只读约束。
 * [POS]: Commands 回归。缩放测试在内存中核对 XML，不安装配置或改动硬件。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class CommandTests: XCTestCase {
    func testScalingAcceptsOneDesktopAndNoInstallationFlags() {
        XCTAssertEqual(CommandAction(["--cli", "scaling", "main"]), .scaling(.main, nil))
        XCTAssertEqual(CommandAction(["--cli", "scaling", "2"]), .scaling(.script("2"), nil))
        XCTAssertEqual(CommandAction(["--cli", "scaling", "ABCD", "My Plan.json"]),
                       .scaling(.script("ABCD"), "My Plan.json"))
        for args in [[], [""], ["main", ""], ["main", "--install"], ["2", "plan.json", "out.plist"]] {
            XCTAssertNil(CommandAction(["--cli", "scaling"] + args))
        }
        XCTAssertNil(CommandAction(["scaling", "main"]))
        XCTAssertNil(CommandAction(["--mcp", "scaling", "main", "plan.json"]))
        XCTAssertNil(DisplayQuery(rawValue: "scaling"))
    }

    private func scalingTarget(native: DisplayOverride.Size? = nil) -> ScalingTarget {
        ScalingTarget(model: .init(vendor: 0x610, product: 0x3a), native: native, rotated: true,
                      matchingNames: ["Other Desk"])
    }

    func testScalingReportKeepsUnrotatedNativeAndUnknownValues() throws {
        let mode = DisplayMode(width: 720, height: 1280, pixelWidth: 1440, pixelHeight: 2560, milliHz: 60_000)
        let screen = DisplayInfo(id: 2, uuid: "Desk", name: "Screen", builtIn: false,
                                 primary: true, current: mode, modes: [mode])
        func report(_ target: ScalingTarget) throws -> [String: Any] {
            let data = try ScalingCommand.report(target, display: screen, state: .absent, modes: screen.modes)
            return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
        let target = scalingTarget(native: .init(width: 3840, height: 2160))
        let values = try report(target)
        XCTAssertEqual(values["displayID"] as? Int, 2)
        XCTAssertEqual(values["installation"] as? String, "absent")
        XCTAssertNil(values["availability"])
        XCTAssertEqual(values["name"] as? String, "Screen")
        XCTAssertEqual(values["native"] as? String, "3840x2160")
        XCTAssertEqual(values["rotated"] as? Bool, true)
        XCTAssertEqual(values["vendor"] as? Int, 0x610)
        XCTAssertEqual(values["product"] as? Int, 0x3a)
        XCTAssertEqual(values["matchingNames"] as? [String], ["Other Desk"])
        XCTAssertEqual(values["installPath"] as? String, target.model.installURL.path)
        XCTAssertTrue(try report(scalingTarget())["native"] is NSNull)
    }

    func testScalingReportDistinguishesMissingFromUnrequestedModes() throws {
        let target = scalingTarget()
        let mode = DisplayMode(width: 720, height: 1280, pixelWidth: 1440, pixelHeight: 2560, milliHz: 60_000)
        let screen = DisplayInfo(id: 2, uuid: "Desk", name: "Screen", builtIn: false,
                                 primary: true, current: mode, modes: [mode])
        func report(_ state: ScalingInstallation.State) throws -> [String: Any] {
            let data = try ScalingCommand.report(target, display: screen, state: state, modes: screen.modes)
            return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
        let plan = ScalingPlan(custom: [.init(width: "1280", height: "720"),
                                        .init(width: "1920", height: "1080")], includeStandard: false)
        let result = try plan.prepare(for: target.model, native: nil)
        let state = try ScalingInstallation(model: target.model).state(for: result)
        let fields = try report(state)
        XCTAssertEqual(fields["installation"] as? String, "managed")
        let audit = try XCTUnwrap(fields["availability"] as? [String: Any])
        XCTAssertEqual(audit["hiDPI"] as? Int, 1)
        XCTAssertEqual(audit["standard"] as? Int, 0)
        XCTAssertEqual(audit["missing"] as? Int, 1)
        XCTAssertEqual(audit["unknown"] as? Int, 0)
        XCTAssertEqual(audit["readOnly"] as? Bool, false)
        let sizes = try XCTUnwrap(audit["sizes"] as? [[String: Any]])
        XCTAssertEqual(sizes.compactMap { $0["width"] as? Int }, [1280, 1920])
        XCTAssertEqual(sizes.compactMap { $0["hiDPI"] as? Bool }, [true, false])
        XCTAssertTrue(sizes.allSatisfy { $0["standard"] is NSNull })
        for invalid in [ScalingInstallation.State.conflict, .managed(result.data)] {
            let unavailable = try report(invalid)
            XCTAssertEqual(unavailable["installation"] as? String, "conflict")
            XCTAssertNil(unavailable["availability"])
        }
    }

    func testScalingExportCombinesFlexibleAndCustomSizesInXML() throws {
        let json = """
        {"flexible":true,"minimum":"1280x720","maximum":"1920x1080","step":320,
         "custom":["1280x720","2048x1152"],"includeStandard":false,"name":" Desk "}
        """
        let target = scalingTarget(native: .init(width: 3840, height: 2160))
        let data = try ScalingCommand.export(Data(json.utf8), for: target)
        var format: PropertyListSerialization.PropertyListFormat = .binary
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: &format) as? [String: Any])
        XCTAssertEqual(format, .xml)
        XCTAssertEqual(plist["DisplayProductName"] as? String, "Desk")
        XCTAssertEqual(plist["DisplayVendorID"] as? Int, 0x610)
        XCTAssertEqual(plist["DisplayProductID"] as? Int, 0x3a)
        XCTAssertNil(plist["IODisplayEDID"])
        let expected = try [1280, 1600, 1920, 2048].map { width in
            try XCTUnwrap(DisplayOverride.Size(width: width, height: width * 9 / 16)).encoded(as: .highDensity)
        }
        XCTAssertEqual(plist["scale-resolutions"] as? [Data], expected)
    }

    func testScalingPlanAcceptsManualPanelOrCustomSizesWithoutNative() throws {
        for json in [#"{"flexible":true,"panel":"1920x1080","step":640}"#, #"{"custom":["1280x720"]}"#] {
            let data = try ScalingCommand.export(Data(json.utf8), for: scalingTarget())
            let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
            let modes = try XCTUnwrap(plist["scale-resolutions"] as? [Data])
            XCTAssertEqual(modes.count, json.contains("flexible") ? 6 : 2)
        }
    }

    func testScalingFileRejectsInvalidOrIgnoredFieldsBeforeExport() {
        for json in [
            "{", "[]", "{}", #"{"flexible":true}"#, #"{"name":"Desk","step":32}"#,
            #"{"name":"Desk","includeStandard":1}"#, #"{"name":"Desk","vendor":1}"#,
            #"{"custom":["1280x720","0x720"]}"#, #"{"custom":["3000000000x800"]}"#,
            #"{"name":"Desk","custom":[{"width":"800","height":"600"}]}"#,
            #"{"flexible":true,"panel":"3840x2160","step":1}"#
        ] {
            XCTAssertThrowsError(try ScalingCommand.export(Data(json.utf8), for: scalingTarget()), json)
        }
    }

    func testLidQueriesAreGlobalAndReadOnly() {
        XCTAssertNotNil(CommandAction(["--cli", "lid"]))
        XCTAssertNotNil(CommandAction(["get", "-lidAngle", "-lidClosed"]))
        XCTAssertNil(CommandAction(["get", "-displayID=1", "-lidAngle"]))
        XCTAssertNil(CommandAction(["set", "-lidClosed=off"]))
        XCTAssertNil(CommandAction(["toggle", "-lidClosed"]))
        XCTAssertNil(CommandAction(["--cli", "lid", "1"]))
    }

    func testLidReportPreservesConflictingPowerReading() throws {
        let reading = LidReading(angle: 0, powerClosed: false, sleepDisabled: true)
        let report = try LidCommand.report.output(reading)
        XCTAssertEqual(report, #"{"angle":0,"closed":true,"powerClosed":false,"sleepDisabled":true}"#)
        let fields = try XCTUnwrap(LidCommand(["get", "-lidAngle", "--lidClosed"]))
        XCTAssertEqual(try fields.output(reading), "0,on")
        let open = LidReading(angle: 90, powerClosed: true)
        XCTAssertEqual(try LidCommand.values([.closed, .angle]).output(open), "off,90")
    }

    func testLidQueryNeverTurnsUnknownIntoOpen() throws {
        let reading = LidReading(angle: nil, powerClosed: false, sleepDisabled: true)
        let report = try LidCommand.report.output(reading)
        XCTAssertEqual(report, #"{"angle":null,"closed":null,"powerClosed":false,"sleepDisabled":true}"#)
        XCTAssertThrowsError(try LidCommand.values([.closed]).output(reading))
        XCTAssertThrowsError(try LidCommand.values([.angle]).output(reading))
        let missing = LidReading(angle: nil, powerClosed: nil)
        XCTAssertThrowsError(try LidCommand.report.output(missing))
    }

    @MainActor
    func testRemovedDisplayIsNotReportedAsConnected() async throws {
        let mode = DisplayMode(width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, milliHz: 60_000)
        let removed = DisplayInfo(id: .max, uuid: "removed", name: "Removed", builtIn: false, primary: false,
                                  current: mode, modes: [mode])
        let state = try await DisplayProperty.connected.read(removed)
        XCTAssertEqual(state, "off")
        do {
            _ = try await DisplayProperty.asleep.read(removed)
            XCTFail("失效编号不能报告睡眠状态。")
        } catch let error as HardwareError {
            XCTAssertEqual(error, .noDevice)
        }
    }

    @MainActor
    func testMissingPanelKeepsIdentityButDoesNotReportStaleSettings() async throws {
        let panel = try XCTUnwrap(BuiltInRecovery(id: .max, uuid: "Panel", builtIn: 1,
                                                 online: 0, mirrored: 0, lid: .init(angle: 90, powerClosed: nil),
                                                 canEnable: true))
        let request = try XCTUnwrap(DisplayRequest(["get", "-uuid=panel", "-name", "-connected"]))
        let answer = try await request.read(desktops: [], panel: panel)
        XCTAssertEqual(answer, "内建显示屏,off")
        let inventory = try XCTUnwrap(DisplayRequest(["get", "-identifiers"]))
        let json = try await inventory.read(desktops: [], panel: panel)
        let device = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
        XCTAssertEqual(device?["UUID"] as? String, "Panel")
        for key in ["resolution", "brightness", "hdr", "edrHeadroom", "potentialEDRHeadroom", "osEDID", "asleep"] {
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

    func testHeadroomIsReadOnlyAndRoutesThroughDesktopSelection() throws {
        let query = try XCTUnwrap(DisplayRequest(["get", "-displayWithMainStatus",
                                                 "-edrHeadroom", "-potentialEDRHeadroom"]))
        XCTAssertEqual(query.properties, [.edrHeadroom, .potentialEDRHeadroom])
        XCTAssertEqual(CommandAction(["--cli", "read", "main", "edrHeadroom", "potentialEDRHeadroom"]),
                       .request(query))
        for key in ["edrHeadroom", "potentialEDRHeadroom"] {
            XCTAssertNil(DisplayRequest(["set", "-displayID=1", "-\(key)=2"]))
        }
    }

    func testPointerAndHardwareSelectors() {
        XCTAssertEqual(DisplayRequest(["get", "-connected", "-asleep"])?.properties, [.connected, .asleep])
        XCTAssertNil(DisplayRequest(["set", "-builtIn=on", "-asleep=on"]))
        XCTAssertEqual(DisplayRequest(["get", "-displayWithMouse", "-connected"])?.target, .mouse)
        XCTAssertEqual(DisplayRequest(["get", "-vendor=1552", "-osEDID"])?.target, .vendor(1552))
        XCTAssertEqual(DisplayRequest(["get", "-model=77", "-displayID"])?.target, .model(77))
        XCTAssertEqual(DisplayRequest(["get", "-serial=12", "-name"])?.target, .serial(12))
        XCTAssertNil(DisplayRequest(["set", "-serial=0", "-brightness=0.5"]))
        XCTAssertNil(DisplayRequest(["get", "-vendor=-1", "-name"]))
    }

    @MainActor
    func testTypedSelectorsIntersectAndNeverPromoteUnknownScreens() async throws {
        let mode = DisplayMode(width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, milliHz: 60_000)
        let screens = (1...4).map { id in
            DisplayInfo(id: UInt32(id), uuid: "device-\(id)", name: "Desk", builtIn: id == 1,
                        primary: id == 2, current: mode, modes: [mode])
        }
        let devices = screens.map(CommandDisplay.init)
        devices[1].virtual = false
        devices[2].virtual = true
        devices[3].virtual = nil
        let hardware = try XCTUnwrap(MonitorIdentity(uncheckedEDID: Data(
            [0, 255, 255, 255, 255, 255, 255, 0, 6, 16, 77, 0, 42, 0, 0, 0] + [UInt8](repeating: 0, count: 112)
        )))
        for device in devices { device.hardware = hardware }
        func ids(_ args: [String]) throws -> [UInt32] {
            let request = try XCTUnwrap(DisplayRequest(["get"] + args + ["-name"]))
            return try request.target.matching(devices).map { $0.endpoint.id }
        }
        XCTAssertEqual(try ids(["-type=Display"]), [1, 2])
        XCTAssertEqual(try ids(["-deviceType=virtualSCREEN", "-objectType=display"]), [3])
        XCTAssertEqual(try ids(["-objectType=display"]), [1, 2, 3, 4])
        XCTAssertEqual(try ids(["-type=Display", "-builtIn=off", "-vendor=1552", "-model=77"]), [2])
        XCTAssertEqual(try ids(["-serial=42", "-builtIn=on"]), [1])
        XCTAssertThrowsError(try ids(["-model=78", "-vendor=1552"]))
        XCTAssertThrowsError(try ids(["-displayWithMainStatus", "-UUID=device-1"]))
        XCTAssertNil(DisplayRequest(["get", "-type=DisplayGroup", "-name"]))
        XCTAssertNil(DisplayRequest(["get", "-objectType=virtualScreen", "-name"]))
        let write = try XCTUnwrap(DisplayRequest(["set", "-name=Desk", "-builtIn=off", "-volume=10%"]))
        XCTAssertThrowsError(try write.target.select(screens, requireUnique: true))
    }

    func testProfilesAreReadOnlyAndUnknownPresetsRemainUnavailable() throws {
        XCTAssertEqual(CommandAction(["get", "-installedColorProfileURLs"]), .installedProfiles)
        XCTAssertEqual(CommandAction(["--cli", "get", "--installedColorProfileURLs"]), .installedProfiles)
        XCTAssertNil(CommandAction(["get", "-name=Desk", "-installedColorProfileURLs"]))
        XCTAssertNil(CommandAction(["set", "-displayID=1", "-colorProfileURL=file:///tmp/profile.icc"]))
        XCTAssertNil(CommandAction(["set", "-displayID=1", "-xdrPreset=1"]))
        let fields = DisplayRequest(["get", "-colorProfileURL", "-xdrPreset", "-xdrPresetList"])
        XCTAssertEqual(fields?.properties, [.colorProfileURL, .preset, .presetList])
        var state = AdvancedCapabilities()
        XCTAssertThrowsError(try DisplayProperty.presetList.presetText(state))
        state.referenceModes = [.init(id: 1, name: "Studio"), .init(id: 3, name: "Print")]
        XCTAssertEqual(try DisplayProperty.presetList.presetText(state), "1 - Studio\n3 - Print")
        XCTAssertThrowsError(try DisplayProperty.preset.presetText(state))
        state.selectedMode = 3
        XCTAssertEqual(try DisplayProperty.preset.presetText(state), "Print")
    }

    func testHardwareLevelsUseScaleForNumbersAndSpanForOffsets() throws {
        func write(_ args: [String]) -> DisplayWrite? {
            DisplayRequest(["set", "-displayID=2"] + args)?.write
        }
        let scale = ["-min=10", "-max=110"]
        XCTAssertEqual(write(scale + ["-hardwareBrightness=60"]), .level(.brightness, 0.5))
        XCTAssertEqual(write(scale + ["-hardwareBrightness=-10", "-offset"]), .offset(.brightness, -0.1))
        XCTAssertEqual(write(["-offset", "-volume=-15%"]), .offset(.volume, -0.15))
        XCTAssertEqual(write(["-offset", "-hardwareContrast", "-value=+0.2"]), .offset(.contrast, 0.2))
        XCTAssertEqual(DisplayLevel.applying(0.1, to: 0.99), 1)
        XCTAssertEqual(DisplayLevel.applying(-0.2, to: 0.15), 0)
        for invalid in [["-min=5", "-max=5", "-volume=5"], ["-offset", "-mute=on"],
                        ["-max=1", "-input=15"], ["-volume=0.5", "-min"], ["-offset", "-volume=inf"],
                        ["-min=0", "-min=1", "-brightness=0.4"], ["-max=nan", "-brightness=1"]] {
            XCTAssertNil(write(invalid))
        }
        let scaled = try XCTUnwrap(DisplayRequest(["get", "-volume"] + scale))
        XCTAssertEqual(scaled.scale.output(fraction: 0.5), "60")
        let limits = try XCTUnwrap(DisplayRequest(["get", "-brightness", "-min", "-max"]))
        XCTAssertEqual(limits.scale.output(fraction: 0.5), "0,1")
        let all = try XCTUnwrap(DisplayRequest(["get", "-brightness", "-max", "-value", "-min"]))
        XCTAssertEqual(all.scale.output(fraction: 0.5), "0.5,0,1")
        XCTAssertNil(DisplayRequest(["get", "-rotation", "-min"]))
        XCTAssertNil(DisplayRequest(["get", "-brightness", "-offset"]))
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
        XCTAssertEqual(CommandAction(["--cli", "resolution"]), .mainMode([.resolution]))
        XCTAssertEqual(CommandAction(["get", "-resolution"]), .mainMode([.resolution]))
        XCTAssertEqual(CommandAction(["get", "-displayWithMainStatus", "-resolution"]), .mainMode([.resolution]))
        XCTAssertEqual(CommandAction(["--cli", "read", "main", "resolution"]), .mainMode([.resolution]))
        XCTAssertNil(CommandAction(["get", "-resolution", "invalid"]))
    }

    func testMainModeReadsBypassDesktopEnumeration() throws {
        // 仅检查命令分派。DisplayRequest.execute 会枚举桌面，不在测试中实际执行。
        for args in [
            ["get", "-displayWithMainStatus", "-resolution"],
            ["--cli", "read", "main", "resolution"],
            ["get", "--hiDPI", "-refreshRate", "-pixelResolution"],
            ["--cli", "read", "main", "refreshRate", "resolution", "hiDPI"]
        ] {
            let action = try XCTUnwrap(CommandAction(args))
            if case .request = action {
                XCTFail("\(args.joined(separator: " ")) 仍走 DisplayRequest.execute 的全桌面枚举")
            }
        }
    }

    @MainActor
    func testMainModeReadsOnceAndMatchesDesktopOutput() async throws {
        let args = ["get", "--displayWithMainStatus", "-refreshRate", "--pixelResolution",
                    "-hiDPI", "-resolution", "-hiDPI"]
        let action = try XCTUnwrap(CommandAction(args))
        let script = ["--cli", "read", "main", "refreshRate", "pixelResolution", "hiDPI", "resolution", "hiDPI"]
        XCTAssertEqual(action, CommandAction(script))
        guard case .mainMode(let metrics) = action else { return XCTFail("未使用主屏当前模式") }
        let regular = try XCTUnwrap(DisplayRequest(args))
        for (mode, expected) in [
            (DisplayMode(width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, milliHz: 59_940),
             "59.94Hz,2560x1440,on,1280x720,on"),
            (DisplayMode(width: 1920, height: 1080, pixelWidth: 1920, pixelHeight: 1080, milliHz: 0),
             "auto,1920x1080,off,1920x1080,off")
        ] {
            let desktop = DisplayInfo(id: 1, uuid: "Main", name: "Desk", builtIn: false, primary: true,
                                      current: mode, modes: [mode])
            let original = try await regular.read(desktops: [desktop], panel: nil)
            var reads = 0
            let output = try DisplayCommand.readMainMode(metrics) {
                reads += 1
                return mode
            }
            XCTAssertEqual(reads, 1)
            XCTAssertEqual(output, expected)
            XCTAssertEqual(output, original)
        }
        XCTAssertThrowsError(try DisplayCommand.readMainMode(metrics) { nil }) {
            XCTAssertEqual($0 as? HardwareError, .noDevice)
        }
    }

    @MainActor func testMainModeListsMatchFullDesktopWithoutNames() async throws {
        let fast = DisplayMode(width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, milliHz: 120000)
        let slow = DisplayMode(width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, milliHz: 59940)
        let other = DisplayMode(width: 960, height: 600, pixelWidth: 1920, pixelHeight: 1200, milliHz: 0)
        let snapshot = DisplayInfo(id: 1, uuid: "fixture", name: "内屏", builtIn: true, primary: true,
                                   current: slow, modes: [other, slow, fast])
        for args in [
            ["get", "-displayWithMainStatus", "-resolution", "-refreshRateList"],
            ["get", "-hiDPI", "-displayModeList"],
            ["get", "-displayModeNumber"],
            ["get", "-displayModeList", "-displayModeNumber", "-refreshRateList", "-refreshRate"]
        ] {
            let action = try XCTUnwrap(CommandAction(args))
            guard case .mainModeList(let fields) = action else { return XCTFail("模式列表无须加载窗口与名称") }
            let request = try XCTUnwrap(DisplayRequest(args))
            let expected = try await request.read(desktops: [snapshot], panel: nil)
            var loads = 0
            let result = try DisplayCommand.readMainModeList(fields, current: slow, available: {
                loads += 1
                return [fast, other, fast]
            })
            XCTAssertEqual(loads, 1)
            XCTAssertEqual(result, expected)
        }
    }

    func testOtherTargetsMixedPropertiesAndWritesKeepDesktopSelection() throws {
        for args in [
            ["get", "-displayWithMainStatus", "-builtIn=on", "-resolution"],
            ["get", "-displayWithMouse", "-hiDPI"],
            ["get", "-displayID=2", "-refreshRate"],
            ["--cli", "read", "2", "pixelResolution"],
            ["--cli", "read", "main", "resolution", "name"],
            ["get", "-displayWithMouse", "-displayModeList"],
            ["get", "-displayModeNumber", "-name"],
            ["get", "-displayWithMainStatus", "-builtIn=on", "-refreshRateList"],
            ["get", "-rotation", "-resolution"],
            ["set", "-displayWithMainStatus", "-resolution=1920x1080"]
        ] {
            let action = try XCTUnwrap(CommandAction(args))
            guard case .request = action else { return XCTFail(args.joined(separator: " ")) }
        }
    }

    func testDisplayModeWriteSyntax() {
        for option in ["-resolution=1280x720", "-hiDPI=on", "--refreshRate=59.94Hz"] {
            XCTAssertNotNil(CommandAction(["set", "-displayID=2", option]))
        }
        let combined = ["set", "-name=Desk", "-resolution=1920x1080", "-hiDPI=on", "-refreshRate=59,94 hz"]
        XCTAssertNotNil(CommandAction(combined))
        XCTAssertEqual(CommandAction(combined), CommandAction(["--cli"] + combined))
        XCTAssertNil(CommandAction(["set", "-resolution=1280x720"]))
        for option in ["-resolution=0x10", "-resolution=100x", "-hiDPI=yes", "-refreshRate=0",
                       "-refreshRate=60.0001", "-refreshRate=40-120Hz", "-refreshRate=ProMotion"] {
            XCTAssertNil(CommandAction(["set", "-name=Desk", option]))
        }
        for option in ["-offset", "-min=0", "-value=off", "-hiDPI=off", "-brightness=0.4"] {
            XCTAssertNil(CommandAction(["set", "-displayID=2", "-hiDPI=on", option]))
        }
    }

    @MainActor
    func testModeSelectionKeepsOmittedFieldsAndRequiresUniqueDesktop() async throws {
        let original = DisplayMode(width: 1280, height: 720, pixelWidth: 1280, pixelHeight: 720, milliHz: 60_000)
        let retina = DisplayMode(width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, milliHz: 60_000)
        let target = DisplayMode(width: 1920, height: 1080, pixelWidth: 3840, pixelHeight: 2160, milliHz: 59_940)
        let near = DisplayMode(width: 1920, height: 1080, pixelWidth: 3840, pixelHeight: 2160, milliHz: 60_000)
        let available = [original, retina, near, target]
        let args = ["set", "-name=Desk", "-refreshRate=59,94 hz", "-resolution=1920x1080", "-hiDPI=on"]
        let request = try XCTUnwrap(DisplayRequest(args))
        guard case .mode(let combined) = request.write else { return XCTFail("显示模式被错误解析为硬件指令") }
        let screens = [UInt32(1), 2].map {
            DisplayInfo(id: $0, uuid: "device-\($0)", name: "Desk", builtIn: false, primary: $0 == 1,
                        current: original, modes: available)
        }
        XCTAssertThrowsError(try request.target.select(screens, requireUnique: true))
        XCTAssertEqual(try combined.select(current: original, available: available), target)
        XCTAssertThrowsError(try combined.select(current: original, available: [near]))
        let density = try XCTUnwrap(ModeCommand([("hidpi", "on")]))
        XCTAssertEqual(try density.select(current: original, available: available), retina)
        let size = try XCTUnwrap(ModeCommand([("resolution", "1920x1080")]))
        XCTAssertEqual(try size.select(current: retina, available: available), near)
        XCTAssertThrowsError(try size.select(current: original, available: available))
        let rate = try XCTUnwrap(ModeCommand([("refreshrate", "60")]))
        XCTAssertEqual(try rate.select(current: target, available: available), near)
        let otherPixels = DisplayMode(width: 1920, height: 1080, pixelWidth: 5760, pixelHeight: 3240, milliHz: 60_000)
        XCTAssertThrowsError(try rate.select(current: target, available: [otherPixels]))
        XCTAssertThrowsError(try size.select(current: retina, available: available + [otherPixels]))
    }

    func testModeReadbackRollbackAndIdentityChanges() throws {
        let original = DisplayMode(width: 1280, height: 720, pixelWidth: 1280, pixelHeight: 720, milliHz: 60_000)
        let requested = DisplayMode(width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, milliHz: 60_000)
        let wrong = DisplayMode(width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, milliHz: 59_940)
        let screen = DisplayInfo(id: 2, uuid: "example", name: "Desk", builtIn: false, primary: true,
                                 current: original, modes: [original, requested])
        let command = try XCTUnwrap(ModeCommand([("hidpi", "on")]))
        var writes = [DisplayMode]()
        func apply(online: () -> Bool = { true }, observed: DisplayMode? = requested,
                   rollback: Bool = true, accepted: Bool = true) throws {
            writes.removeAll()
            var current: DisplayMode? = original
            try command.apply(to: screen, available: screen.modes, matches: online, read: { current }) { next in
                writes.append(next)
                if next == original {
                    if rollback { current = next }
                    return rollback
                }
                current = observed
                return accepted
            }
        }
        try apply()
        XCTAssertEqual(writes, [requested])
        XCTAssertThrowsError(try apply(observed: wrong)) { XCTAssertEqual($0 as? ModeCommand.Failure, .restored) }
        XCTAssertEqual(writes, [requested, original])
        XCTAssertThrowsError(try apply(observed: nil)) { XCTAssertEqual($0 as? ModeCommand.Failure, .restored) }
        XCTAssertEqual(writes, [requested, original])
        XCTAssertThrowsError(try apply(observed: wrong, rollback: false)) {
            XCTAssertEqual($0 as? ModeCommand.Failure, .restoreFailed)
        }
        XCTAssertThrowsError(try apply(observed: original, accepted: false))
        XCTAssertEqual(writes, [requested])
        // 系统已接受切换但仍报告旧值时，重新提交原模式，避免延后生效。
        XCTAssertThrowsError(try apply(observed: original, accepted: true))
        XCTAssertEqual(writes, [requested, original])
        XCTAssertThrowsError(try apply(online: { false })) { XCTAssertEqual($0 as? ModeCommand.Failure, .changed) }
        XCTAssertEqual(writes, [])
        XCTAssertThrowsError(try apply(online: { writes.isEmpty }, observed: wrong)) {
            XCTAssertEqual($0 as? ModeCommand.Failure, .changed)
        }
        XCTAssertEqual(writes, [requested])
        let same = try XCTUnwrap(ModeCommand([("hidpi", "off")]))
        try same.apply(to: screen, available: screen.modes, matches: { true }, read: { original }) { _ in
            XCTFail("模式已匹配，不应写入")
            return false
        }
    }

    func testPropertyQueriesPreserveOrderAndSupportDoubleHyphens() throws {
        let args = ["get", "--displayWithMainStatus", "-resolution", "-hiDPI", "--refreshRate", "-identifier=name"]
        let request = try XCTUnwrap(DisplayRequest(args))
        XCTAssertEqual(request.target, .main)
        XCTAssertEqual(request.properties, [.mode(.resolution), .mode(.hiDPI), .mode(.rate), .name])
        XCTAssertEqual(CommandAction(args), CommandAction(["--cli", "read", "main", "resolution", "hiDPI", "refreshRate", "name"]))
        XCTAssertEqual(DisplayRequest(["get", "-identifiers"])?.target, .all)
        XCTAssertEqual(DisplayRequest(["get", "-displayID=2", "-hdr"])?.target, .id(2))
        XCTAssertEqual(DisplayRequest(["get", "-ddc", "-vcp=0x10"])?.properties, [.ddc(16)])
        XCTAssertEqual(DisplayRequest(["get", "-vcp=98", "-ddc"])?.properties, [.ddc(98)])
        XCTAssertNil(DisplayRequest(["get", "-ddc"]))
        XCTAssertNil(DisplayRequest(["get", "-hardwareFactoryReset"]))
        XCTAssertEqual(DisplayRequest(["get", "-resolution", "-displayID=1", "-name=Test"])?.target,
                       .intersection([.id(1), .name("Test")]))
    }

    func testWriteSyntaxRequiresSingleTargetAndHardwareValue() {
        XCTAssertEqual(DisplayRequest(["set", "-name=Desk", "-brightness=75%"])?.write, .level(.brightness, 0.75))
        XCTAssertEqual(DisplayRequest(["set", "-UUID=ABCD", "-hardwareContrast", "-value=0.1"])?.write,
                       .level(.contrast, 0.1))
        XCTAssertEqual(DisplayRequest(["set", "-displayID=3", "-mute=off"])?.write, .mute(false))
        XCTAssertEqual(DisplayRequest(["set", "-displayWithMainStatus", "-changeInputSource=15"])?.write, .input(15))
        for option in ["-brightness=80", "-volume=101%", "-hardwareContrast=-1%", "-volume=nan", "-mute=true",
                       "-input=0", "-hdr=true", "-connected=off", "-ddc=16"] {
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
        let fields: [DisplayProperty] = [.mode(.resolution), .mode(.pixels), .mode(.hiDPI), .mode(.rate), .name, .main]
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

    @MainActor
    func testResolutionRequiresUniqueTarget() async throws {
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

    func testMainModeSnapshotOmitsUnknownDepthAndDeviceIdentity() throws {
        let mode = DisplayMode(width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, milliHz: 59940)
        for bits in [nil, 8, 10] as [Int?] {
            let data = try JSONEncoder().encode(DisplayQuery.MainMode(mode: mode, depth: bits))
            let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            XCTAssertEqual(Set(json.keys), bits == nil ? ["mode", "hiDPI"] : ["mode", "hiDPI", "colorDepth"])
            XCTAssertEqual(json["colorDepth"] as? Int, bits)
            XCTAssertEqual(json["hiDPI"] as? Bool, true)
            XCTAssertEqual((json["mode"] as? [String: Int])?["milliHz"], 59940)
        }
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
                       ["list_displays", "list_modes", "get_hardware", "get_edid", "get_main_mode"])
        XCTAssertEqual(CommandAction(["--cli", "main-mode"]), .read(.mainMode, nil))
        let entry = try XCTUnwrap(tools.last)
        let schema = try XCTUnwrap(entry["inputSchema"] as? [String: Any])
        XCTAssertNil(schema["required"])
        XCTAssertEqual(schema["additionalProperties"] as? Bool, false)
        XCTAssertEqual((entry["annotations"] as? [String: Bool])?["readOnlyHint"], true)
        XCTAssertNil(CommandAction(["--cli", "main-mode", "2"]))
        for params in [#"{"name":"get_main_mode","arguments":{"display":"2"}}"#,
                       #"{"name":"set"}"#, #"{"name":"list_displays","arguments":{"brightness":40}}"#,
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
