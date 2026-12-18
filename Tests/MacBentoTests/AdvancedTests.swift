/**
 * [INPUT]: 读取铰链报告、内建屏与摄像头模式、设备分类、信号和单调时钟。
 * [OUTPUT]: 验证合盖判定、摄像头区域、设备类别与虚拟屏强防误判、信号格式、断开保护、漏报重连兜底与断屏持久化，不写实体屏。
 * [POS]: 默认使用离线数据。按实测场景分别核对外屏桌面、独立内屏保持唤醒与可选睡眠。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
import CoreGraphics
@testable import MacBento

final class AdvancedTests: XCTestCase {
    @MainActor func testClosedLidWithoutExternalDesktop() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["MACBENTO_TEST_SLEEPING_LID"] == "1",
                          "仅在合盖且只连接内屏时检查睡眠。只读取状态。")
        try await checkSinglePanel(asleep: true)
    }

    @MainActor func testClosedLidLeavesOnlyPanelAwake() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["MACBENTO_TEST_AWAKE_LID"] == "1",
                          "仅在合盖、只连接内屏且未选择睡眠时核对。只读取状态。")
        try await checkSinglePanel(asleep: false)
    }

    @MainActor private func checkSinglePanel(asleep: Bool) async throws {
        var count: UInt32 = 0
        XCTAssertEqual(CGGetOnlineDisplayList(0, nil, &count), .success)
        XCTAssertEqual(count, 1)
        XCTAssertEqual(LidReading.read().angle, 0)
        let screens = DisplayCatalog.screens(includeModes: false)
        let panel = try XCTUnwrap(screens.first(where: \.builtIn))
        XCTAssertEqual(CGDisplayIsOnline(panel.id), 1)
        XCTAssertEqual(CGDisplayIsAsleep(panel.id), asleep ? 1 : 0)
        if asleep { XCTAssertNil(ScalingTarget.inspect(panel, screens: screens)) }
        let request = try XCTUnwrap(DisplayRequest(["get", "-builtIn=on", "-connected", "-asleep"]))
        let state = try await request.read(desktops: screens, panel: nil)
        XCTAssertEqual(state, asleep ? "on,on" : "on,off")
    }

    @MainActor func testClosedLidWithExternalDesktop() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["MACBENTO_TEST_CLOSED_LID"] == "1",
                          "需要合上屏盖并使用外接屏。只读取状态。")
        let screens = DisplayCatalog.screens(includeModes: false)
        XCTAssertFalse(screens.contains(where: \.builtIn))
        let panel = try XCTUnwrap(AdvancedDisplayAPI.missingBuiltIn(among: screens))
        XCTAssertEqual(panel.state, .closed)
    }

    func testAngleWinsOverStalePowerFlag() {
        let angle = LidSensor.decode([1, 0, 0])
        XCTAssertEqual(angle, 0)
        let sample = LidReading(angle: angle, powerClosed: false, sleepDisabled: true)
        XCTAssertEqual(sample.closed, true)
        XCTAssertEqual(sample.powerClosed, false)
        XCTAssertEqual(LidReading(angle: 1, powerClosed: true).closed, false)
        XCTAssertEqual(LidSensor.decode([1, 115, 0]), 115)
        XCTAssertNil(LidSensor.decode([0, 0, 0]))
        XCTAssertNil(LidSensor.decode([1, 0]))
        XCTAssertNil(LidSensor.decode([1, 0, 1]))
        XCTAssertNil(LidReading(angle: nil, powerClosed: false, sleepDisabled: true).closed)
        XCTAssertEqual(LidReading(angle: nil, powerClosed: true).closed, true)
    }

    private let start = ContinuousClock.now
    private let target = DisplayEndpoint(id: 5, uuid: "fixture", name: "测试显示器")

    private func mode(_ width: Int, _ height: Int, density: Int = 2, milliHz: Int = 60000) -> DisplayMode {
        DisplayMode(width: width, height: height, pixelWidth: width * density,
                    pixelHeight: height * density, milliHz: milliHz)
    }

    private func camera(_ current: DisplayMode, _ safe: [DisplayMode], native: DisplayMode? = nil,
                        builtIn: Bool = true, visible: Bool = false) -> CameraArea? {
        let display = DisplayInfo(id: 1, uuid: "panel", name: "内建屏", builtIn: builtIn,
                                  primary: true, current: current, modes: safe)
        return CameraArea(display: display, native: native ?? mode(1440, 932), safeModes: safe,
                          cameraAreasVisible: visible)
    }

    func testCameraAreaHasReversibleModesWithRoundedLogicalHeight() throws {
        let full = mode(1710, 1107), below = mode(1710, 1068)
        let safe = [full, below, mode(1710, 1068, density: 1), mode(1710, 1068, milliHz: 59940)]
        let pair = try XCTUnwrap(camera(full, safe, visible: true))
        XCTAssertEqual(pair.below, below)
        XCTAssertEqual(pair.full, full)
        XCTAssertEqual(camera(below, safe), pair)
        XCTAssertNil(camera(below, safe, visible: true))
    }

    func testStandardPanelsAndExternalDisplaysCannotOfferCameraToggle() {
        let full = mode(1440, 932), below = mode(1440, 900)
        let safe = [full, below]
        XCTAssertNil(camera(below, safe, native: below))
        XCTAssertNil(camera(full, safe, builtIn: false, visible: true))
        XCTAssertNil(camera(mode(1440, 810), safe))
        XCTAssertNil(camera(full, [full]))
    }

    func testCameraAreaRejectsChangedDensityRateWidthAndAmbiguousOptions() {
        let full = mode(1710, 1107)
        for other in [mode(1710, 1068, density: 1), mode(1710, 1068, milliHz: 59940), mode(1440, 900)] {
            XCTAssertNil(camera(full, [full, other]))
        }
        XCTAssertNil(camera(full, [full, mode(1710, 1068), mode(1710, 1069)]))
        let automatic = mode(1512, 982, milliHz: 0), alternate = mode(1512, 945, milliHz: 0)
        XCTAssertEqual(camera(automatic, [automatic, alternate], native: automatic)?.below, alternate)
    }

    func testOnlyAnIdentifiedDisconnectedPanelCanReconnect() {
        func panel(builtIn: Int32 = 1, uuid: String? = "panel", online: Int32 = 0,
                   mirrored: Int32 = 0, closed: Bool = false, supported: Bool = true) -> BuiltInRecovery? {
            BuiltInRecovery(id: 1, uuid: uuid, builtIn: builtIn, online: online, mirrored: mirrored,
                            lid: .init(angle: nil, powerClosed: closed), canEnable: supported)
        }
        XCTAssertNil(panel(builtIn: 0, online: 1))
        XCTAssertNil(panel(builtIn: -1))
        XCTAssertNil(panel(uuid: nil))
        XCTAssertNil(panel(online: -1))
        XCTAssertEqual(panel()?.state, .disconnected)
        XCTAssertEqual(panel(closed: true)?.state, .closed)
        XCTAssertEqual(panel(online: 1, mirrored: 1)?.state, .mirrored)
        XCTAssertEqual(panel(online: 1)?.state, .unavailable)
        XCTAssertEqual(panel(mirrored: -1)?.state, .unavailable)
        XCTAssertEqual(panel(supported: false)?.state, .unavailable)
    }

    func testSignalCandidatesMatchTheActiveTiming() throws {
        func row(_ id: Int, virtual: Bool = false) -> [String: Any] {
            ["ID": id, "Depth": 10, "PixelEncoding": 2, "EOTF": 2, "DynamicRange": 1,
             "Colorimetry": 7, "IsVirtual": virtual]
        }
        let timing: [String: Any] = [
            "HorizontalAttributes": ["Active": 3840],
            "VerticalAttributes": ["Active": 2160, "SyncRate": 60 * 65536, "PreciseSyncRate": 3928230],
            "ColorModes": [row(1, virtual: true), row(2), row(3), row(3)],
            "UnsafeColorElementIDs": [2], "DSCRequiredColorElementIDs": [3]
        ]
        let result = try XCTUnwrap(DisplaySignal(active: timing, width: 3840, height: 2160,
                                               transport: ["Upstream": "DP", "Downstream": "HDMI"]))
        XCTAssertEqual(result.transport, "DisplayPort → HDMI")
        XCTAssertEqual(try XCTUnwrap(result.refresh), 59.94, accuracy: 0.001)
        XCTAssertEqual(result.candidates.map(\.id), [3])
        let option = try XCTUnwrap(result.candidates.first)
        XCTAssertEqual(option.transfer, "HDR PQ")
        XCTAssertEqual(option.depth, "10 位")
        XCTAssertEqual(option.encoding, "YCbCr 4:2:2")
        XCTAssertEqual(option.range, "有限范围")
        XCTAssertTrue(option.compressed)
        XCTAssertNil(DisplaySignal(active: timing, width: 1920, height: 1080, transport: nil))
    }

    func testIncompleteFormatsAreIgnoredAndUnknownCodesRemainUnknown() throws {
        XCTAssertNil(SignalFormat(id: 1, row: [:], compressed: false))
        let row = ["Depth": 8, "PixelEncoding": 98, "EOTF": 99, "DynamicRange": 2]
        let unknown = try XCTUnwrap(SignalFormat(id: 1, row: row, compressed: false))
        XCTAssertEqual(unknown.encoding, "编码 98")
        XCTAssertEqual(unknown.transfer, "曲线 99")
        XCTAssertEqual(unknown.range, "范围未知")
    }

    func testVirtualStateDistinguishesMissingEvidenceFromPhysicalDisplays() {
        XCTAssertNil(AdvancedDisplayAPI.virtualState([:]))
        XCTAssertNil(AdvancedDisplayAPI.virtualState(["kCGDisplayIsAirPlay": false]))
        XCTAssertEqual(AdvancedDisplayAPI.virtualState(["kCGDisplayIsVirtualDevice": true]), true)
        XCTAssertEqual(AdvancedDisplayAPI.virtualState(["kCGDisplayIsVirtualDevice": false]), false)
        XCTAssertEqual(AdvancedDisplayAPI.virtualState(["IODisplayLocation": "IOService:/display"]), false)
        for key in ["kCGDisplayIsAirPlay", "kCGDisplayIsSidecar"] {
            XCTAssertEqual(AdvancedDisplayAPI.virtualState([key: true, "kCGDisplayIsVirtualDevice": false]), true)
        }
    }

    func testVirtualScreensAndUnknownDevicesCannotServeAsFallback() {
        let edid = Data(repeating: 0, count: 128)
        XCTAssertFalse(AdvancedDisplayAPI.isPhysicalDisplay([:]))
        XCTAssertFalse(AdvancedDisplayAPI.isPhysicalDisplay(["IODisplayEDID": Data()]))
        for key in ["kCGDisplayIsVirtualDevice", "kCGDisplayIsAirPlay", "kCGDisplayIsSidecar"] {
            XCTAssertFalse(AdvancedDisplayAPI.isPhysicalDisplay([key: true, "IODisplayEDID": edid]))
        }
        XCTAssertTrue(AdvancedDisplayAPI.isPhysicalDisplay(["IODisplayEDID": edid]))
        XCTAssertTrue(AdvancedDisplayAPI.isPhysicalDisplay(["IODisplayLocation": "IOService:/test"]))
    }

    func testLosingTheRemainingScreenImmediatelyCancelsDisconnect() {
        let preview = DisplayPreview(target: target, original: .connected(true), requested: .connected(false), start: start)
        XCTAssertEqual(preview.decision(now: start, observed: .connected(false), hasOtherScreen: true), .allowConfirmation)
        XCTAssertEqual(preview.decision(now: start, observed: .connected(false), hasOtherScreen: false), .restore)
        XCTAssertEqual(preview.decision(now: start, observed: nil, hasOtherScreen: false), .restore)
    }

    func testOnlyReadBackChangesCanBeKept() {
        let preview = DisplayPreview(target: target, original: .hdr(false), requested: .hdr(true), start: start)
        XCTAssertEqual(preview.decision(now: start, observed: .hdr(false), hasOtherScreen: false), .wait)
        XCTAssertEqual(preview.decision(now: start, observed: nil, hasOtherScreen: false), .wait)
        XCTAssertEqual(preview.decision(now: start + .seconds(5), observed: nil, hasOtherScreen: true), .restore)
        XCTAssertEqual(preview.decision(now: start + .seconds(5), observed: .hdr(true), hasOtherScreen: false), .allowConfirmation)
    }

    func testDeadlineTakesPriorityOverLateConfirmation() {
        let preview = DisplayPreview(target: target, original: .rotation(0), requested: .rotation(90), start: start)
        let deadline = start + .seconds(DisplayPreview.timeout)
        XCTAssertEqual(preview.decision(now: deadline, observed: .rotation(90), hasOtherScreen: true), .restore)
        XCTAssertEqual(preview.decision(now: deadline - .milliseconds(1), observed: .rotation(90),
                                        hasOtherScreen: false), .allowConfirmation)
    }

    func testReconnectDisplayIDFallsBackToDirectIDWhenSystemListOmitsDisabledDisplay() {
        let panel = DisplayEndpoint(id: 1, uuid: "panel-uuid", name: "内建显示屏")
        // 1) UUID 在系统清单中命中（即使编号变化）
        XCTAssertEqual(
            AdvancedDisplayAPI.reconnectDisplayID(
                for: panel, allIDs: [2, 7],
                identity: { $0 == 7 ? "panel-uuid" : "ext-uuid" },
                isOnline: { $0 == 2 }
            ),
            7
        )
        // 2) 清单中保留原编号且 UUID 暂时为空
        XCTAssertEqual(
            AdvancedDisplayAPI.reconnectDisplayID(
                for: panel, allIDs: [1, 2],
                identity: { $0 == 1 ? nil : "ext-uuid" },
                isOnline: { $0 == 2 }
            ),
            1
        )
        // 3) SLSGetDisplayList 漏报已断开的 1 号屏时直连目标 ID 兜底
        XCTAssertEqual(
            AdvancedDisplayAPI.reconnectDisplayID(
                for: panel, allIDs: [2],
                identity: { $0 == 2 ? "ext-uuid" : nil },
                isOnline: { $0 == 2 }
            ),
            1
        )
        XCTAssertEqual(
            AdvancedDisplayAPI.reconnectDisplayID(
                for: panel, allIDs: [2],
                identity: { $0 == 1 ? "panel-uuid" : "ext-uuid" },
                isOnline: { $0 == 2 }
            ),
            1
        )
        // 4) 目标 ID 被其他在线屏复用或 UUID 不匹配时拒绝误连
        XCTAssertNil(
            AdvancedDisplayAPI.reconnectDisplayID(
                for: panel, allIDs: [1, 2],
                identity: { $0 == 1 ? "other-uuid" : "ext-uuid" },
                isOnline: { _ in true }
            )
        )
        XCTAssertNil(
            AdvancedDisplayAPI.reconnectDisplayID(
                for: panel, allIDs: [2],
                identity: { $0 == 1 ? "other-uuid" : "ext-uuid" },
                isOnline: { $0 == 2 }
            )
        )
        let zero = DisplayEndpoint(id: 0, uuid: "panel-uuid", name: "内建显示屏")
        XCTAssertNil(
            AdvancedDisplayAPI.reconnectDisplayID(
                for: zero, allIDs: [2],
                identity: { _ in nil },
                isOnline: { _ in false }
            )
        )
    }

    func testMacBentoVirtualVendorAndOwnedDisplayAreAlwaysVirtual() {
        let misleadingInfo: [String: Any] = [
            "IODisplayLocation": "IOService:/AppleMobileCLCD2",
            "IODisplayEDID": Data(repeating: 0, count: 128),
            "kCGDisplayIsVirtualDevice": false
        ]
        XCTAssertEqual(
            AdvancedDisplayAPI.virtualState(misleadingInfo, vendorID: AdvancedDisplayAPI.macBentoVirtualVendor),
            true
        )
        XCTAssertEqual(
            AdvancedDisplayAPI.virtualState(misleadingInfo, vendorID: 0x0610, ownedVirtual: true),
            true
        )
        XCTAssertEqual(
            AdvancedDisplayAPI.virtualState(["IODisplayLocation": "IOService:/display"],
                                            vendorID: AdvancedDisplayAPI.macBentoVirtualVendor),
            true
        )
    }

    func testRecoveryStorePersistsAndClearsDisconnectedDisplays() throws {
        let suite = "MacBentoTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DisplayRecoveryStore(defaults: defaults)
        let builtIn = DisplayEndpoint(id: 1, uuid: "built-in", name: "内建显示屏")
        let external = DisplayEndpoint(id: 2, uuid: "ext-1", name: "外接显示器")

        XCTAssertNil(store.loadLidDisconnected())
        XCTAssertEqual(store.loadManualDisconnected(), [])
        XCTAssertNil(store.loadLastBuiltIn())

        store.saveLidDisconnected(builtIn)
        XCTAssertEqual(store.loadLidDisconnected(), builtIn)
        store.saveLidDisconnected(nil)
        XCTAssertNil(store.loadLidDisconnected())

        store.saveManualDisconnected([builtIn, external])
        XCTAssertEqual(store.loadManualDisconnected(), [builtIn, external])
        store.saveManualDisconnected([])
        XCTAssertEqual(store.loadManualDisconnected(), [])

        store.recordBuiltIn(builtIn)
        XCTAssertEqual(store.loadLastBuiltIn(), builtIn)
        let updated = DisplayEndpoint(id: 3, uuid: "built-in", name: "内建显示屏")
        store.recordBuiltIn(updated)
        XCTAssertEqual(store.loadLastBuiltIn(), updated)
    }
}
