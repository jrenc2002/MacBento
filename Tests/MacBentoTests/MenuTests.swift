/**
 * [INPUT]: 用独立偏好域保存快捷键和虚拟屏。AppKit 离屏排列菜单控件，不改动用户设备。
 * [OUTPUT]: 验证工具搜索、计算与菜单行为。覆盖窗口微调、进程趋势、截图裁剪、布局预览、常用颜色、模式编号等双语关键词、内外屏入口、分屏动作、合盖独立开关、屏幕断开、缩放对齐与手动调节。
 * [POS]: 只检查 Interface 的导航和菜单布局，不要求可见窗口和辅助功能授权。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import XCTest
@testable import MacBento

final class MenuTests: XCTestCase {
    @MainActor func testLidMonitoringAloneDoesNotLoadWorkspace() throws {
        let name = "MacBento.MenuLid." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: LidModeController.preference)
        for sleep in [false, true] {
            defaults.set(sleep, forKey: LidModeController.sleepPreference)
            XCTAssertTrue(LidModeController.needsLaunch(in: defaults))
            XCTAssertFalse(Workspace.needsLaunch(menuOnly: true, defaults: defaults))
            XCTAssertTrue(Workspace.needsLaunch(menuOnly: false, defaults: defaults))
        }
        defaults.set("saved", forKey: LayoutProtection.selectionKey)
        XCTAssertTrue(Workspace.needsLaunch(menuOnly: true, defaults: defaults))
        defaults.removeObject(forKey: LayoutProtection.selectionKey)
        for key in [VirtualStore.key, ShortcutController.bindingsKey] {
            defaults.set(Data([1]), forKey: key)
            XCTAssertTrue(Workspace.needsLaunch(menuOnly: true, defaults: defaults))
            defaults.removeObject(forKey: key)
        }
    }

    @MainActor func testWorkspaceKeepsOriginalLidControllerAndItsIndependentPreferences() throws {
        let name = "MacBento.MenuTakeover." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: LidModeController.sleepPreference)
        let controller = LidModeController(defaults: defaults)
        XCTAssertFalse(LidModeController.needsLaunch(in: defaults))
        let workspace = Workspace(lidMode: controller)
        XCTAssertTrue(workspace.lidMode === controller)
        XCTAssertTrue(workspace.lidMode.sleepWhenAlone)
        XCTAssertFalse(workspace.lidMode.enabled)
        XCTAssertNil(defaults.object(forKey: LidModeController.preference))
    }

    @MainActor func testMenuOnlyDefersWorkspaceUnlessBackgroundWorkIsConfigured() async throws {
        let name = "MacBento.MenuLaunch." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertTrue(Workspace.needsLaunch(menuOnly: false, defaults: defaults))
        XCTAssertFalse(Workspace.needsLaunch(menuOnly: true, defaults: defaults))
        defaults.set(true, forKey: LidModeController.sleepPreference)
        XCTAssertFalse(Workspace.needsLaunch(menuOnly: true, defaults: defaults))
        defaults.set("saved", forKey: LayoutProtection.selectionKey)
        XCTAssertTrue(Workspace.needsLaunch(menuOnly: true, defaults: defaults))
        defaults.removeObject(forKey: LayoutProtection.selectionKey)
        for key in [VirtualStore.key, ShortcutController.bindingsKey] {
            defaults.set(Data([1]), forKey: key)
            XCTAssertTrue(Workspace.needsLaunch(menuOnly: true, defaults: defaults))
            defaults.removeObject(forKey: key)
            XCTAssertFalse(Workspace.needsLaunch(menuOnly: true, defaults: defaults))
        }
    }

    @MainActor func testMenuOnlyIgnoresClearedBindingsAndManualVirtualDisplays() async throws {
        let name = "MacBento.MenuLaunch." + UUID().uuidString
        let preferences = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { preferences.removePersistentDomain(forName: name) }
        func needsLaunch() -> Bool { Workspace.needsLaunch(menuOnly: true, defaults: preferences) }

        let encoder = JSONEncoder()
        let binding = ShortcutKey(code: 0, flags: [.command, .option], characters: "A")
        preferences.set(try encoder.encode([ShortcutAction.showWindow: binding]), forKey: ShortcutController.bindingsKey)
        XCTAssertTrue(needsLaunch())
        preferences.set(try encoder.encode([ShortcutAction: ShortcutKey]()), forKey: ShortcutController.bindingsKey)
        XCTAssertFalse(needsLaunch(), "已删除最后一个快捷键")
        preferences.removeObject(forKey: ShortcutController.bindingsKey)
        preferences.set(try encoder.encode([VirtualProfile]()), forKey: VirtualStore.key)
        XCTAssertFalse(needsLaunch(), "旧版留下的空虚拟屏列表")

        let store = VirtualStore(defaults: preferences) { _ in
            XCTFail("检查启动偏好时不应启动虚拟屏")
            throw CocoaError(.userCancelled)
        }
        var profile = VirtualProfile(id: 1, name: "预览")
        store.save(profile)
        XCTAssertFalse(needsLaunch(), "手动连接的虚拟屏")
        store.setRestore(true, for: profile.id)
        XCTAssertTrue(needsLaunch())
        profile.link = VirtualLink(members: ["test": "外接屏"])
        store.save(profile)
        XCTAssertTrue(needsLaunch())
        store.remove(profile.id)
        XCTAssertNil(preferences.data(forKey: VirtualStore.key))
        XCTAssertFalse(needsLaunch(), "已删除最后一块虚拟屏")
    }

    func testToolsShareUniqueRoutesAndSupportMultipleSearchTerms() {
        let groups = ToolGroup.catalog(screens: [], panel: nil)
        func found(_ text: String) -> [Page] {
            groups.compactMap { $0.matching(text) }.flatMap(\.entries).map(\.id)
        }
        XCTAssertEqual(found(""), [.tiling, .launcher, .capture, .imageExport, .textScan, .plainText, .pixel, .qrCode,
                                   .layout, .groups, .virtual, .stream, .battery, .activity, .audio, .network, .shortcuts])
        XCTAssertEqual(found("活动监视器 内存"), [.activity])
        XCTAssertEqual(found("CPU 进程"), [.activity])
        XCTAssertEqual(found("截屏"), [.capture])
        XCTAssertEqual(found("录屏"), [.capture])
        let tools: [(Page, [String])] = [
            (.layout, ["参照屏对齐", "布局预览", "重命名布局", "align displays", "layout preview"]),
            (.pixel, ["常用颜色", "命名色", "CSS", "SwiftUI", "AppKit", "swatches"]),
            (.capture, ["截图裁剪", "截屏裁剪", "crop screenshot", "文字标注", "自动序号", "step numbers", "text labels"]),
            (.groups, ["同步变化量", "亮度差", "delta sync"]),
            (.tiling, ["窗口微调", "微移", "窗口贴边", "nudge window", "resize window", "自定边角", "拖动预设", "snap areas"]),
            (.plainText, ["JSON 格式化", "JSON 压缩", "JSON 校验", "Base64", "URL 编码", "URL 解码", "minify JSON"]),
            (.virtual, ["虚拟屏复制", "复制为新配置", "duplicate virtual display"]),
            (.stream, ["画中画方案", "重开原屏", "pip setup"]),
            (.activity, ["进程趋势", "CPU 峰值", "process trend", "process peak", "父子进程", "进程跳转", "parent process", "child process"]),
            (.capture, ["录屏画质", "帧率上限", "录屏 1080p", "recording fps"]),
            (.shortcuts, ["外屏 静音 快捷指令", "对比度 自动化", "monitor volume shortcuts"]),
            (.launcher, ["时间戳", "unix timestamp", "时间换算"]),
            (.groups, ["分项同步", "独立来源", "sync receivers"]),
            (.stream, ["指针定位", "画中画 指针", "pip cursor"]),
            (.shortcuts, ["虚拟屏 快捷指令", "切换虚拟屏", "virtual shortcuts"]),
            (.capture, ["截图标注", "实心遮盖", "screenshot markup"]),
            (.battery, ["电池趋势", "电池功率", "battery trend"]),
            (.stream, ["画中画 暂停", "继续串流", "pause pip"]),
            (.virtual, ["匹配实体屏", "比例倍数", "virtual aspect ratio"])
        ]
        for (page, terms) in tools {
            for term in terms { XCTAssertEqual(found(term), [page], term) }
        }
        for term in ["录屏 系统声音", "system audio recording", "录屏 麦克风", "microphone"] {
            XCTAssertEqual(found(term), [.capture])
        }
        XCTAssertEqual(found("图片 OCR"), [.textScan])
        XCTAssertEqual(found("屏幕识别"), [.textScan, .qrCode])
        XCTAssertEqual(found("框选 扫码"), [.qrCode])
        XCTAssertEqual(found("色板"), [.pixel])
        XCTAssertEqual(found("图片取色"), [.pixel])
        XCTAssertEqual(found("HDR 快捷指令"), [.shortcuts])
        XCTAssertEqual(found("旋转 自动化"), [.shortcuts])
        XCTAssertEqual(found("图片 HEIC"), [.imageExport])
        XCTAssertEqual(found("图片压缩"), [.imageExport])
        XCTAssertEqual(found("resize PNG"), [.imageExport])
        XCTAssertEqual(found("去重 空行"), [.plainText])
        XCTAssertEqual(found("plain text"), [.plainText])
        XCTAssertEqual(found("计算器"), [.launcher])
        XCTAssertEqual(found("单位换算"), [.launcher])
        XCTAssertEqual(found("unit conversion"), [.launcher])
        XCTAssertEqual(found("拖动分屏"), [.tiling])
        XCTAssertEqual(found("拖边"), [.tiling])
        XCTAssertEqual(found("子进程"), [.activity])
        XCTAssertEqual(found("进程详情"), [.activity])
        XCTAssertEqual(found("二维码 PNG"), [.qrCode])
        XCTAssertEqual(found("QR 识别"), [.qrCode])
        XCTAssertEqual(found("电量 监控"), [.battery])
        XCTAssertEqual(ShortcutAction.allCases.compactMap(\.captureAction), CaptureAction.allCases)
        XCTAssertTrue(ShortcutAction.allCases.allSatisfy { $0.title != $0.rawValue })
        XCTAssertEqual(found("窗口 分屏"), [.tiling])
        XCTAssertEqual(found("网格 grid"), [.tiling])
        XCTAssertEqual(found("应用 拼音"), [.launcher])
        XCTAssertEqual(found("RGB 取色"), [.pixel])
        XCTAssertEqual(ShortcutAction.allCases.compactMap(\.windowTile), WindowTile.allCases)
        XCTAssertEqual(found("HiDPI 虚拟"), [.virtual])
        XCTAssertEqual(found("菜单栏 启动"), [.shortcuts])
        XCTAssertEqual(found("双窗分屏"), [.tiling])
        XCTAssertEqual(found("电量提醒"), [.battery])
        XCTAssertEqual(found("顶排 媒体键"), [.shortcuts])
        XCTAssertEqual(found("亮度键"), [.shortcuts])
        XCTAssertEqual(found("音量"), [.audio, .shortcuts])
        XCTAssertEqual(found("外屏 音量键"), [.shortcuts])
        XCTAssertEqual(found("防休眠请求"), [.battery])
        XCTAssertEqual(found("阻止睡眠"), [.battery])
        XCTAssertEqual(found("sleep assertions"), [.battery])
        XCTAssertEqual(found("指定屏幕 录屏"), [.capture])
        XCTAssertEqual(found("整屏目标"), [.capture])
        XCTAssertEqual(found("声音 均衡器"), [.audio])
        XCTAssertEqual(found("audio eq"), [.audio])
        XCTAssertEqual(found("pip"), [.stream])
        XCTAssertTrue(found("声音 镜像").isEmpty)
    }

    func testHingeSearchTargetsOnlyTheBuiltInDisplay() {
        let mode = DisplayMode(width: 1280, height: 800, pixelWidth: 2560, pixelHeight: 1600, milliHz: 60000)
        let screens = [true, false].enumerated().map { index, builtIn in
            DisplayInfo(id: UInt32(index + 1), uuid: String(index), name: "Display", builtIn: builtIn,
                        primary: builtIn, current: mode, modes: [mode])
        }
        let groups = ToolGroup.catalog(screens: screens, panel: nil)
        for term in ["传输色彩", "signal format", "YCbCr"] {
            XCTAssertEqual(groups.compactMap { $0.matching(term) }.flatMap(\.entries).map(\.id), [.screen(2)])
        }
        for term in ["分辨率收藏", "系统模式", "mode slots", "渲染位深", "bit depth", "模式筛选", "放大率", "已配置", "magnification", "坏点", "灰阶", "屏幕检测", "dead pixel", "monitor test"] {
            XCTAssertEqual(groups.compactMap { $0.matching(term) }.flatMap(\.entries).map(\.id), [.screen(1), .screen(2)])
        }
        XCTAssertEqual(groups.compactMap { $0.matching("色彩预设") }.flatMap(\.entries).map(\.id), [.screen(1), .screen(2)])
        XCTAssertEqual(groups.compactMap { $0.matching("画面保护") }.flatMap(\.entries).map(\.id), [.screen(1), .screen(2)])
        XCTAssertEqual(groups.compactMap { $0.matching("XDR") }.flatMap(\.entries).map(\.id), [.screen(1)])
        XCTAssertEqual(groups.compactMap { $0.matching("电视电源") }.flatMap(\.entries).map(\.id), [.screen(2)])
        XCTAssertEqual(groups.compactMap { $0.matching("合盖") }.flatMap(\.entries).map(\.id), [.screen(1)])
    }

    @MainActor func testDisconnectClosesMenuInsteadOfRetargeting() async {
        _ = NSApplication.shared
        let model = Workspace()
        let mode = DisplayMode(width: 1024, height: 768, pixelWidth: 2048, pixelHeight: 1536, milliHz: 60_000)
        func monitor(_ id: UInt32, builtIn: Bool) -> DisplayInfo {
            DisplayInfo(id: id, uuid: "test-\(id)", name: "Test", builtIn: builtIn,
                        primary: !builtIn, current: mode, modes: [mode])
        }
        let external = monitor(.max - 1, builtIn: false)
        let laptop = monitor(.max - 2, builtIn: true)
        model.screens = [external, laptop]
        let menu = QuickMenu(workspace: model, preferred: laptop.uuid)
        let closed = expectation(description: "关掉失去目标的菜单")
        menu.onTopologyChange = { closed.fulfill() }
        _ = menu.view
        let devices = menu.view.subviews.flatMap(\.subviews).compactMap { $0 as? NSPopUpButton }
        XCTAssertTrue(devices.contains { $0.selectedItem?.representedObject as? String == laptop.uuid })
        model.screens = [external]
        await fulfillment(of: [closed], timeout: 1)
        withExtendedLifetime(menu) {}
    }

    @MainActor func testRowSpansMenuAndPinsTrailingControl() async {
        _ = NSApplication.shared
        let left = MenuControls.label("文字更大", small: true)
        let size = MenuControls.label("1920 × 1080", small: true)
        size.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let right = MenuControls.label("空间更多", small: true)
        let row = MenuControls.row(left, size, right)
        row.setFrameSize(row.fittingSize)
        row.layoutSubtreeIfNeeded()
        // 原生标签在排版边界外保留文字绘制空间。
        XCTAssertEqual(right.alignmentRect(forFrame: right.frame).maxX, MenuControls.width, accuracy: 1)
        XCTAssertEqual(size.alignmentRect(forFrame: size.frame).midX, MenuControls.width / 2, accuracy: 4)
    }

    @MainActor func testMissingBacklightNeverEnablesAnInventedValue() async {
        _ = NSApplication.shared
        let control = MenuLevel("硬件亮度")
        control.display(nil)
        XCTAssertFalse(control.slider.isEnabled)
        XCTAssertTrue(control.slider.isHidden)
        control.display(0.64, writable: false)
        XCTAssertFalse(control.slider.isEnabled)
        XCTAssertEqual(control.slider.doubleValue, 0.64, accuracy: 0.001)
        control.display(0.3)
        XCTAssertTrue(control.slider.isEnabled)
        XCTAssertFalse(control.slider.isHidden)
    }

    @MainActor func testManualBrightnessStartsAtCrossoverWithoutDisplayingAnInventedLevel() async {
        _ = NSApplication.shared
        let control = MenuLevel("组合亮度")
        control.showManualLevel(at: 0.125, description: "移动滑块同步两路亮度")
        XCTAssertEqual(control.slider.doubleValue, 0.125)
        XCTAssertTrue(control.slider.isEnabled)
        let labels = control.row.subviews.compactMap { $0 as? NSTextField }.filter { !$0.isHidden }
        XCTAssertTrue(labels.contains { $0.stringValue == "手动" })
        XCTAssertFalse(labels.contains { $0.stringValue.contains("%") })
        control.display(0.7)
        XCTAssertTrue(labels.contains { $0.stringValue == "70%" })
    }

    @MainActor func testManualAudioOffersSynchronizationWithoutClaimingAPercentage() async {
        _ = NSApplication.shared
        let control = MenuLevel("组合音量")
        control.display(0.7)
        control.showManualLevel()
        XCTAssertTrue(control.slider.isEnabled)
        let labels = control.row.subviews.compactMap { $0 as? NSTextField }.filter { !$0.isHidden }
        XCTAssertTrue(labels.contains { $0.stringValue == "手动" })
        XCTAssertFalse(labels.contains { $0.stringValue.contains("%") })
        control.display(nil)
        XCTAssertFalse(control.slider.isEnabled)
    }
}
