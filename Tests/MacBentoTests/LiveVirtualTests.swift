/**
 * [INPUT]: 仅在显式启用时用 VirtualAutomation 驱动独立 VirtualStore，驱动 AppKit 事件循环接收桌面变更。CaptureDisplay 读取当前桌面。ScreenRegion 换算框选坐标。ReadRotationIntent 读取当前屏幕方向。ModeInspection 读取虚拟屏标志与渲染位深。JSONCommand 对照主屏与全部桌面读取结果，在已核验虚拟屏上设置并读回模式。
 * [OUTPUT]: 核对快捷指令连接状态、屏幕分类、物理尺寸、自定比例的精确倍数、录屏选区和相邻放大率，验证搜索、模式保护、按编号写入并读回、文本与 JSON 命令、快捷指令切换。确认旧采集目标在改尺寸和断开后失效，验证快捷指令不会读到其他桌面。
 * [POS]: 避开默认配置。只操作本次连接产生且不属于原桌面的显示器编号。仅生成采集参数，不启动录制。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import AppIntents
import XCTest
@testable import MacBento

final class LiveVirtualTests: XCTestCase {
    @MainActor private func waitFor(_ phase: String, _ condition: () -> Bool) async throws {
        // XCTest 没有运行应用的事件循环。分发系统事件后再检查新的模式快照。
        let deadline = Date(timeIntervalSinceNow: 5)
        while Date() < deadline {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(50))
            pumpEvents()
        }
        throw LiveFailure.timeout(phase)
    }

    @MainActor private func pumpEvents() {
        autoreleasepool {
            while let event = NSApp.nextEvent(matching: .any, until: .distantPast,
                                               inMode: .default, dequeue: true) {
                NSApp.sendEvent(event)
            }
        }
    }

    private enum LiveFailure: Error { case timeout(String) }

    @MainActor
    func testTemporaryHiDPIModes() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["MACBENTO_TEST_VIRTUAL"] == "1",
                          "仅在允许短暂改变桌面数量时运行。")
        _ = NSApplication.shared
        let initial = DisplayCatalog.screens()
        let suite = "io.github.jrenc2002.MacBento.tests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = VirtualStore(defaults: defaults)
        var draft = VirtualDraft(store.draft())
        let shape = try XCTUnwrap(VirtualMatch.custom(width: 16, height: 9, longEdge: 1280, hiDPI: true))
        draft.apply(shape, associate: nil)
        draft.spacing = .multiple
        draft.start = "80"
        draft.end = "100"
        draft.multiple = "1"
        var profile = draft.preview
        profile.size = .inches(27)
        let widths = Array(stride(from: UInt32(1280), through: 1024, by: -16))
        XCTAssertEqual(profile.modes.map(\.width), widths)
        // 同一份放大率草稿只在内存生成。把 200% 到 205% 交给虚拟屏，保留 80% 至 100% 的精确比例模式。
        var plan = ScalingPlan()
        plan.flexible = true
        plan.magnificationStep = 1
        plan.minimum.width = "1248"
        plan.maximum.width = "1280"
        let basis = try XCTUnwrap(DisplayOverride.Size(width: 2560, height: 1440))
        let model = DisplayOverride(vendor: 0x3C44, product: 1)
        let fine = try plan.prepare(for: model, native: basis)
        XCTAssertEqual(fine.sizes.count, 6)
        profile.customModes = fine.sizes.filter { $0.width != 1280 }.map {
            VirtualMode(width: UInt32($0.width), height: UInt32($0.height), refreshRate: 60)
        }
        XCTAssertEqual(profile.automaticModes.map(\.width), Array(widths.dropFirst()))
        let expected = try XCTUnwrap(profile.physicalSize)
        store.save(profile)
        let selectedProfile = try ShortcutVirtualDisplay(profile).resolve(in: store.profiles)
        let automation = VirtualAutomation.system(store)
        XCTAssertFalse(try automation.connected(selectedProfile))
        // 快捷指令会等待系统回读。测试宿主没有 NSApplication.run，在等待期间继续分发屏幕通知。
        let events = Task { @MainActor in
            while !Task.isCancelled {
                self.pumpEvents()
                do { try await Task.sleep(for: .milliseconds(50)) }
                catch { return }  // 测试退出时取消事件泵，连接与断开的失败由调用方抛出。
            }
        }
        defer {
            events.cancel()
            store.disconnect(profile.id)
        }
        try await automation.set(true, for: selectedProfile)
        XCTAssertTrue(try automation.connected(selectedProfile))
        XCTAssertNil(store.failures[profile.id])
        let id = try XCTUnwrap(store.connections[profile.id]?.displayID)
        func live() -> DisplayInfo? { DisplayCatalog.screens().first { $0.id == id } }
        try await waitFor("连接") { live() != nil }
        let created = try XCTUnwrap(live())
        guard !initial.contains(where: { $0.id == id || $0.uuid == created.uuid }),
              CGDisplayVendorNumber(id) == 0x3C44, CGDisplayIsInMirrorSet(id) == 0 else {
            return XCTFail("无法验证独立虚拟屏身份，跳过写入。")
        }
        let physical = CGDisplayScreenSize(id)
        print("Size in millimeters", physical)
        // 此机的系统按整 PPI 返回毫米数。两个方向都必须符合申请的像素密度。
        XCTAssertEqual(2560 * 25.4 / physical.width, expected.pixelsPerInch, accuracy: 0.5)
        XCTAssertEqual(1440 * 25.4 / physical.height, expected.pixelsPerInch, accuracy: 0.5)
        XCTAssertEqual(CGDisplayModelNumber(id), 1)
        XCTAssertEqual(CGDisplaySerialNumber(id), profile.id)
        let preferred = DisplayMode(width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, milliHz: 60000)
        print("Initial", created.current.id, "expected", preferred.id)
        try await waitFor("首选模式") { live()?.current == preferred }
        let desktop = try XCTUnwrap(live())
        // 双屏下核对完整响应，包含本地化名称、UUID、模式列表与传统文本。
        let mainQuery = ["get", "-displayWithMainStatus", "-resolution", "-displayModeList", "-json"]
        let main = DisplayCatalog.screens(.init(includeModes: true, mainOnly: true))
        let all = DisplayCatalog.screens(.init(includeModes: true, mainOnly: false, inspectModes: true))
        if !initial.isEmpty { XCTAssertGreaterThan(all.count, main.count) }
        XCTAssertEqual(main.map(\.id), [CGMainDisplayID()])
        let filtered = await JSONCommand.respond(mainQuery)
        let reference = await JSONCommand.respond(mainQuery, screens: { _ in all })
        XCTAssertTrue(filtered.success)
        XCTAssertEqual(filtered.data, reference.data)
        print("Main lookup verified", main.count, "of", all.count)
        let selected = try DisplayTarget.virtual(true).select([desktop], requireUnique: true)
        XCTAssertEqual(selected.map(\.id), [id])
        XCTAssertThrowsError(try DisplayTarget.virtual(false).select([desktop], requireUnique: true))
        let hidpi = desktop.modes.filter(\.hiDPI)
        print("HiDPI", hidpi.map(\.id))
        for mode in profile.modes {
            XCTAssertTrue(hidpi.contains {
                $0.width == mode.width && $0.height == mode.height && $0.pixelWidth == mode.width * 2
                    && $0.pixelHeight == mode.height * 2
            })
        }
        print("Ratio steps verified", widths.count, "total requested", profile.modes.count)
        let available = ScalingAvailability(modes: hidpi, rotated: false)
        XCTAssertTrue(Set(fine.sizes).isSubset(of: available.high))
        var search = ModeFilter()
        search.query = "203% HiDPI"
        let results = search.results(in: desktop.modes, favorites: [], nativeWidth: basis.width)
        let reports = ModeInspection.read(desktop)
        XCTAssertTrue(Set(profile.modes.map { Int($0.width) }).isSubset(of: Set(reports.keys.map(\.width))))
        var combined = search
        combined.aspects = ["16:9", "16:10"]
        combined.rates = [59_940, 60_000]
        let depths = Set(reports.values.compactMap(\.depth))
        if let bits = reports[desktop.current]?.depth {
            let query = try XCTUnwrap(DisplayRequest(["get", "-displayID=\(id)", "-colorDepth"]))
            let value = try await query.execute()
            XCTAssertEqual(value, String(bits))
        }
        combined.depths = depths
        let checked = combined.results(in: desktop.modes, favorites: [], nativeWidth: basis.width,
                                       inspections: reports)
        let expectedReports = results.filter { mode in
            combined.aspects.contains(ModeFilter.ratio(mode)) && combined.rates.contains(mode.milliHz)
                && (depths.isEmpty || reports[mode]?.depth != nil)
        }
        XCTAssertEqual(checked, expectedReports)
        print("Mode inspection verified", reports.count, "distinct modes", depths.sorted(), "bits per channel")
        let nearby = try XCTUnwrap(results.first { $0.width == 1261 && $0.height == 709 && $0.milliHz == 60000 })
        print("Fine steps", fine.sizes.count, "selected", nearby.id)
        let next = try XCTUnwrap(hidpi.first {
            $0.width != desktop.current.width && [1024, 1280].contains($0.width)
        })
        // MARK: - 在真实多屏坐标下验证选屏。只生成参数，不启动截屏或录屏进程。
        func captureTarget() -> CaptureDisplay? {
            CaptureDisplay.current().first { $0.id == id && $0.uuid == desktop.uuid }
        }
        try await waitFor("整屏目标") { captureTarget()?.frame.size.width == CGFloat(preferred.width) }
        let target = try XCTUnwrap(captureTarget())
        let area = CGRect(x: target.frame.minX + 40, y: target.frame.minY + 28, width: 180, height: 72)
        let selection = try ScreenRegion(area: area, displays: CaptureDisplay.current())
        XCTAssertEqual(selection.local, CGRect(x: 40, y: 28, width: 180, height: 72))
        XCTAssertEqual(selection.display, target)
        // 仅组装系统声音录屏的选区，不申请授权或创建采集流。
        let capture = CapturePlan(.recordArea, delay: 0, clipboard: false,
                                  origin: .panel(microphone: false, systemAudio: true))
        let audioPlan = try SystemRecordingPlan(capture, area: area, displays: CaptureDisplay.current())
        XCTAssertEqual(audioPlan.region.local, selection.local)
        XCTAssertEqual(audioPlan.region.display, target)
        let rotation = ReadRotationIntent()
        rotation.display = ShortcutDisplay(desktop)
        let originalRotation = try await rotation.perform()
        XCTAssertEqual(originalRotation.value?.degrees, Int32(CGDisplayRotation(id).rounded()))
        let source = CapturePlan.Origin.panel(microphone: false)
        let movie = CapturePlan(.recordScreen, delay: 3, clipboard: false, origin: source, display: target)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("unused.mov")
        func arguments() throws -> [String] {
            try movie.arguments(file: file, displays: CaptureDisplay.current())
        }
        let first = try arguments()
        if target.primary {
            XCTAssertTrue(first.contains("-D1"))
        } else {
            let frame = CGDisplayBounds(id)
            let region = "-R\(Int(frame.minX)),\(Int(frame.minY)),\(preferred.width),\(preferred.height)"
            XCTAssertTrue(first.contains(region))
            XCTAssertFalse(first.contains("-D1"))
        }

        let trial = ModeTrial(defaults: defaults)
        defer { trial.revert() }
        trial.preview(nearby, on: desktop)
        try await waitFor("放大率 203%") { live()?.current == nearby }
        trial.revert()
        try await waitFor("放大率还原") { live()?.current == desktop.current && captureTarget() == target }
        print("Magnification verified", nearby.id, "restored", desktop.current.id)
        trial.preview(next, on: desktop)
        XCTAssertTrue(trial.pending)
        try await waitFor("切换") { live()?.current == next }
        try await waitFor("整屏边界变化") { captureTarget()?.frame.size.width == CGFloat(next.width) }
        XCTAssertThrowsError(try arguments()) { XCTAssertEqual($0 as? CaptureError, .displayChanged) }
        XCTAssertFalse(selection.display.available(in: CaptureDisplay.current()))
        let secondRotation = try await rotation.perform()
        XCTAssertEqual(secondRotation.value, originalRotation.value)
        trial.revert()
        try await waitFor("还原") { live()?.current == desktop.current }
        try await waitFor("整屏目标还原") { captureTarget() == target }
        XCTAssertEqual(try arguments(), first)
        print("Restored", desktop.current.id, "after", next.id)
        // 命令行必须同时匹配虚拟屏类别、刚建立的编号和 UUID。
        for mode in [next, desktop.current] {
            let request = try XCTUnwrap(DisplayRequest([
                "set", "-type=VirtualScreen", "-displayID=\(id)", "-UUID=\(desktop.uuid)",
                "-resolution=\(mode.width)x\(mode.height)", "-hiDPI=on", "-refreshRate=60Hz"
            ]))
            let result = try await request.execute()
            XCTAssertEqual(result, #"{"confirmed":true}"#)
            try await waitFor("命令行读回") { live()?.current == mode }
            print("CLI verified", mode.id)
        }
        // 只对测试创建的虚拟屏执行一次写入及一次读回。模式变化后仍须指向同一屏幕。
        for mode in [next, desktop.current] {
            let size = "\(mode.width)x\(mode.height)"
            let request = """
            {"commands":["set","get"],"parameters":{"type":"VirtualScreen","displayID":"\(id)",
             "UUID":"\(desktop.uuid)","resolution":"\(size)","hiDPI":"on","refreshRate":"60Hz"}}
            """
            let reply = await JSONCommand.respond(["json", "-request=" + request])
            XCTAssertTrue(reply.success)
            let data = try XCTUnwrap(JSONSerialization.jsonObject(with: reply.data) as? [String: Any])
            let items = try XCTUnwrap(data["results"] as? [[String: Any]])
            XCTAssertEqual(items.count, 6)
            for item in items {
                let target = try XCTUnwrap(item["target"] as? [String: Any])
                XCTAssertEqual(target["UUID"] as? String, desktop.uuid)
                XCTAssertEqual(target["displayID"] as? UInt32, id)
            }
            let reads = items.filter { $0["operation"] as? String == "get" }
            XCTAssertEqual(reads.compactMap { $0["feature"] as? String }, ["resolution", "hiDPI", "refreshRate"])
            XCTAssertEqual(reads.first?["value"] as? String, size)
            XCTAssertTrue(items.filter { $0["operation"] as? String == "set" }.allSatisfy {
                $0["writeState"] as? String == "confirmed"
            })
            try await waitFor("JSON 命令读回") { live()?.current == mode }
            print("JSON verified", mode.id)
        }
        // 列表下标只在当前桌面有效。先重新列出本次连接的虚拟屏，再按它的编号读回。
        for mode in [next, desktop.current] {
            let source = try XCTUnwrap(live())
            let index = try XCTUnwrap(source.modes.firstIndex(of: mode))
            let target = ["-type=VirtualScreen", "-displayID=\(id)", "-UUID=\(desktop.uuid)"]
            let numbered = try XCTUnwrap(DisplayRequest(["set"] + target + ["-displayModeNumber=\(index)"]))
            _ = try await numbered.execute()
            try await waitFor("模式编号读回") { live()?.current == mode }
            let read = try XCTUnwrap(DisplayRequest(["get"] + target + ["-displayModeNumber"]))
            let number = try await read.execute()
            let actual = try XCTUnwrap(live())
            XCTAssertEqual(Int(number), actual.modes.firstIndex(of: mode))
            print("Mode number verified", number, mode.id)
        }
        // 直接执行快捷指令动作，使用同一台已核验虚拟屏的模式选项。
        let query = ModeEntityQuery()
        for mode in [next, desktop.current] {
            let desired = ShortcutMode(display: ShortcutDisplay(desktop), mode: mode)
            let options = try await query.entities(for: [desired.id])
            let choice = try XCTUnwrap(options.first)
            let selected = try choice.display.resolve()
            guard selected.id == id, selected.uuid == created.uuid, AdvancedDisplayAPI.isVirtual(id) == true
            else { return XCTFail("快捷指令目标已变化") }
            let action = SetDisplayModeIntent()
            action.configuration = choice
            _ = try await action.perform()
            try await waitFor("快捷指令读回") { live()?.current == mode }
            print("Intent verified", mode.id)
        }
        // 只把刚核实的虚拟屏交给保护规则。不启用事件订阅或弹出确认窗。
        let recovery = ModeRecovery(trial: trial)
        for mode in [next, desktop.current] {
            let current = try XCTUnwrap(live())
            guard current.uuid == created.uuid, AdvancedDisplayAPI.isVirtual(id) == true else {
                return XCTFail("保护目标已变化")
            }
            let saved = ModeProtection(resolution: mode, milliHz: 60000)
            trial.preferences[current.uuid] = saved
            XCTAssertNil(recovery.restore(screens: [current, current]))
            let change = try XCTUnwrap(recovery.restore(screens: [current]))
            XCTAssertEqual(change.1, mode)
            XCTAssertTrue(trial.automatic)
            XCTAssertFalse(trial.preferences[current.uuid].enabled)
            try await waitFor("保护读回") { live()?.current == mode }
            trial.keep()
            XCTAssertEqual(trial.preferences[current.uuid], saved)
            XCTAssertFalse(trial.pending)
            print("Protection verified", mode.id)
        }
        let priorMode = live()?.current
        try await automation.set(true, for: selectedProfile)
        XCTAssertEqual(live()?.current, priorMode)
        XCTAssertEqual(store.connections[profile.id]?.displayID, id)
        try await automation.set(false, for: selectedProfile)
        XCTAssertFalse(try automation.connected(selectedProfile))
        try await waitFor("断开") { !DisplayCatalog.isOnline(id) && live() == nil }
        print("Connection verified", "offline → online → unchanged → offline")
        XCTAssertNil(captureTarget())
        XCTAssertFalse(selection.display.available(in: CaptureDisplay.current()))
        do {
            _ = try await rotation.perform()
            XCTFail("断开后不应改读其他屏幕")
        } catch HardwareError.noDevice {
            // 断开后保留原来的唯一身份。系统只有一块屏幕时也不能改用主屏。
        }
        XCTAssertThrowsError(try arguments()) { XCTAssertEqual($0 as? CaptureError, .displayChanged) }
        let state = try await DisplayProperty.connected.read(desktop)
        XCTAssertEqual(state, "off")
        for previous in initial {
            XCTAssertEqual(DisplayCatalog.screens().first { $0.uuid == previous.uuid }?.current, previous.current)
        }
    }
}
