/**
 * [INPUT]: DisplayDelegate 传入合盖控制器并通知桌面变更。工作区刷新屏幕列表和虚拟屏关联。顶排媒体键与自定义键共用调节路径，亮度键按偏好选屏。连续选档锁定起始屏，松键后核实桌面与缩放范围。
 * [OUTPUT]: Workspace 同步当前屏幕的星标与收藏编号，记录最近在线内建屏供断屏兜底。按后台任务决定启动时机，向模式保护传递桌面变化，分发双窗分屏、工具入口与调节键。音量键按独立偏好选择当前输出或唯一外屏。防休眠键只切换临时请求。色彩收藏锁定指针屏或菜单选屏。图片转换和纯文本动作只打开页面，不读取文件或剪贴板。
 * [POS]: 应用级状态只保留一个实例。快捷键复用模式试用和显示器睡眠请求，避开正在试用的布局和高级设置。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import Combine

enum Page: Hashable {
    case tools, screen(CGDirectDisplayID)
    case layout, groups, virtual, stream, audio, shortcuts, network
    case tiling, launcher, pixel, battery, capture, textScan, qrCode, activity, plainText, imageExport
}

@MainActor
final class Workspace: ObservableObject {
    // 模拟合盖可独立运行。布局与模式保护、全局快捷键和自动虚拟屏预加载工作区。
    static func needsLaunch(menuOnly: Bool, defaults: UserDefaults) -> Bool {
        !menuOnly || defaults.string(forKey: LayoutProtection.selectionKey) != nil
            || ModePreferences(defaults: defaults).enabled
            || ShortcutController.needsLaunch(in: defaults)
            || MediaKeyOptions.load(defaults).active
            || VirtualStore.needsLaunch(in: defaults)
    }

    @Published var screens = [DisplayInfo]()
    @Published private(set) var missingPanel: BuiltInRecovery?
    @Published var page: Page? = .tools
    @Published var favorites = [String: Set<String>]()
    @Published var groups = DisplayGroup.load(from: .standard) {
        didSet {
            if let data = try? JSONEncoder().encode(groups) {
                UserDefaults.standard.set(data, forKey: DisplayGroup.key)
            }
        }
    }
    let trial = ModeTrial()
    lazy var modeRecovery = ModeRecovery(trial: trial)
    let lidMode: LidModeController
    let backlightChanges = PassthroughSubject<CGDirectDisplayID, Never>()
    private let backlightKeys = BacklightKeys()
    let monitorAudioChanges = PassthroughSubject<(DisplayInfo, DDCFeature, DDCReading), Never>()
    private lazy var volumeKeys = VolumeKeys()
    private let scalePreview = ScaleKeyPreview()
    private var combinedWrites = [String: UUID]()
    private var started = false
    var openWindow: (() -> Void)?
    var closePopover: (() -> Void)?

    init(lidMode: LidModeController? = nil) {
        self.lidMode = lidMode ?? LidModeController()
        refresh()
    }

    func start() {
        guard !started else { return }
        started = true
        lidMode.isPreviewing = { [weak self] in
            self?.trial.pending == true || LayoutSession.shared.deadline != nil || DisplayTrial.shared.busy
        }
        lidMode.onChange = { [weak self] in self?.refreshPanel() }
        lidMode.start()
        VirtualStore.shared.restore(screens: screens)
        LayoutSession.shared.startProtection { [weak self] in
            self?.trial.pending == true || DisplayTrial.shared.busy
        }
        modeRecovery.start(bypass: NSEvent.modifierFlags.contains(.option))
        WindowTiler.shared.start()
        MediaKeys.shared.start { [weak self] in self?.perform($0) }
        ShortcutController.shared.start(perform: { [weak self] in self?.perform($0) },
                                        release: { [weak self] in self?.releaseScale($0) })
    }

    func refresh() {
        scalePreview.cancel()
        let previous = missingPanel?.target
        screens = DisplayCatalog.screens()
        if let builtIn = screens.first(where: \.builtIn) {
            DisplayRecoveryStore(defaults: .standard).recordBuiltIn(
                DisplayEndpoint(id: builtIn.id, uuid: builtIn.uuid, name: builtIn.name)
            )
        }
        if started {
            VirtualStore.shared.update(screens: screens)
            modeRecovery.update()
        }
        refreshPanel()
        lidMode.screensChanged()
        for display in screens {
            favorites[display.uuid] = Set(UserDefaults.standard.stringArray(forKey: display.favoriteKey) ?? [])
        }
        if case let .screen(id) = page {
            if let previous, previous.id == id,
               let active = screens.first(where: { $0.uuid == previous.uuid }) {
                page = .screen(active.id)
            } else if missingPanel?.target.id != id && !screens.contains(where: { $0.id == id }) {
                page = nil
            }
        }
        if page == nil { page = .tools }
    }

    func refreshPanel() {
        let updated = AdvancedDisplayAPI.missingBuiltIn(among: screens)
        if missingPanel != updated { missingPanel = updated }
    }

    func toggleFavorite(_ display: DisplayInfo, mode: DisplayMode? = nil) {
        let slots = ModeSlots(uuid: display.uuid)
        favorites[display.uuid] = slots.toggle((mode ?? display.current).id, on: display)
    }

    func assignFavorite(_ mode: DisplayMode, to slot: Int, on display: DisplayInfo) {
        let matches = screens.filter { $0.uuid == display.uuid }
        guard matches.count == 1, let screen = matches.first, screen.id == display.id,
              let saved = ModeSlots(uuid: display.uuid).assign(mode, to: slot, on: screen) else { return }
        favorites[display.uuid] = saved
    }

    func restore() {
        scalePreview.cancel()
        trial.revert()
        restoreBrightness()
    }

    func restoreBrightness() {
        combinedWrites.removeAll()
        ColorController.shared.restoreAll()
    }

    // MARK: - 硬件下限按屏幕制定。组合调节不借用其他屏幕的量程或组设置。
    func setCombined(_ position: Double, on screen: DisplayInfo, options: BrightnessOptions) async throws {
        guard combinedWrites[screen.uuid] == nil else { throw HardwareError.writeFailed }
        let operation = UUID()
        combinedWrites[screen.uuid] = operation
        defer {
            if combinedWrites[screen.uuid] == operation { combinedWrites[screen.uuid] = nil }
            backlightChanges.send(screen.id)
        }
        let color = ColorController.shared
        let previous = color.brightness(for: screen.id)
        try await options.apply(position, isCurrent: {
            combinedWrites[screen.uuid] == operation &&
                DisplayCatalog.isOnline(screen.id) && DisplayCatalog.identity(screen.id) == screen.uuid &&
                color.brightness(for: screen.id) == previous
        }, read: {
            try await DisplayHardware.backlight(for: screen.id)
        }, write: { level in
            try await DisplayHardware.setLevel(level, feature: .brightness, for: screen.id, expectedUUID: screen.uuid)
        }, dim: { level in
            color.setBrightness(level, for: screen.id)
            guard color.brightness(for: screen.id) == level else { throw HardwareError.writeFailed }
        })
    }

    private var pointerScreen: CGDirectDisplayID? {
        let point = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(point) }
        return screen?.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID
    }

    // MARK: - 仅按亮度键或音量键且指定焦点时才读取窗口。分辨率、刷新率和 HiDPI 仍由鼠标位置决定。
    private func focusedFrame() -> CGRect? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        if app.processIdentifier == getpid() {
            guard let window = NSApp.keyWindow, let top = NSScreen.screens.first?.frame.maxY else { return nil }
            return WindowTile.topDown(window.frame, primaryTop: top)
        }
        return WindowAccess.focusedFrame(pid: app.processIdentifier)
    }

    private func changeVolume(_ action: ShortcutAction) {
        let target = VolumeTarget.load()
        let feedback = ShortcutController.shared
        if target == .output {
            let audio = AudioController.shared
            audio.prepareForShortcut()
            if action == .mute { audio.toggleMute() }
            else if let delta = action.delta(using: .load()) { audio.adjustVolume(by: delta) }
            feedback.showFeedback(symbol: audio.muted == true ? "speaker.slash.fill" : "speaker.wave.2.fill",
                                  title: audio.warning ?? audio.outputName, value: audio.volume)
            return
        }
        guard let display = target.display(screens: screens, pointer: pointerScreen, focus: focusedFrame,
                                           bounds: CGDisplayBounds, output: AudioOutput.defaultName) else {
            feedback.showFeedback(symbol: "display", title: "找不到唯一的目标外屏", value: nil)
            return
        }
        let command: MonitorAudio
        if action == .mute { command = .toggleMute }
        else if let delta = action.delta(using: .load()) { command = .volume([delta]) }
        else { return }
        Task {
            do {
                try await volumeKeys.submit(command, to: display) { next in
                    guard target == VolumeTarget.load() else { throw CancellationError() }
                    return try await DisplayHardware.adjustAudio(next, on: display)
                } report: { feature, reading in
                    monitorAudioChanges.send((display, feature, reading))
                    let mute = feature == .mute
                    let muted = mute && reading.current == 1
                    let suffix = mute ? (muted ? " · 已静音" : " · 已取消静音") : ""
                    feedback.showFeedback(symbol: muted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                                          title: display.name + suffix, value: mute ? nil : reading.fraction,
                                          displayID: display.id)
                }
            } catch is CancellationError {
                return
            } catch {
                feedback.showFeedback(symbol: "exclamationmark.triangle", title: error.localizedDescription,
                                      value: nil, displayID: display.id)
            }
        }
    }

    private func changeBrightness(_ action: ShortcutAction) {
        guard let delta = action.delta(using: .load()) else { return }
        let target = UserDefaults.standard.string(forKey: BrightnessTarget.key)
            .flatMap(BrightnessTarget.init(rawValue:)) ?? .pointer
        let displays = target.select(action, screens: screens, pointer: pointerScreen,
                                     focus: focusedFrame, bounds: CGDisplayBounds)
        let standard = action.standardAction
        let dedicated = standard == .panelUp || standard == .panelDown
        let feedback = ShortcutController.shared
        guard !displays.isEmpty else {
            if dedicated, let missingPanel { show(.screen(missingPanel.target.id)) }
            let message = target == .focus && !dedicated ? "未能定位焦点窗口" : "目标屏幕不可用"
            feedback.showFeedback(symbol: "display", title: message, value: nil)
            return
        }
        let synchronize = dedicated || target != .all
        Task {
            var results = [(String, Double)]()
            var failure: String?
            for display in displays {
                do {
                    if let level = try await adjustBrightness(standard, delta: delta, on: display, synchronize: synchronize) {
                        results.append((display.name, level))
                    }
                } catch { failure = error.localizedDescription }
            }
            if displays.count > 1, !results.isEmpty {
                feedback.showFeedback(symbol: "sun.max.fill", title: "已调节 \(results.count) 块屏幕", value: nil)
            } else if let result = results.first {
                feedback.showFeedback(symbol: "sun.max.fill", title: result.0, value: result.1,
                                      displayID: displays.first?.id)
            } else if let failure {
                feedback.showFeedback(symbol: "exclamationmark.triangle", title: failure, value: nil)
            }
        }
    }

    private func adjustBrightness(_ action: ShortcutAction, delta: Double, on display: DisplayInfo,
                                  synchronize: Bool) async throws -> Double? {
        guard DisplayCatalog.identity(display.id) == display.uuid else { throw HardwareError.noDevice }
        if action == .brighter || action == .dimmer {
            let color = ColorController.shared
            let old = color.brightness(for: display.id)
            let next = min(1, max(0, old + delta))
            if synchronize { dim(display, to: next) }
            else { color.setBrightness(next, for: display.id) }
            return color.brightness(for: display.id)
        }
        if action == .combinedUp || action == .combinedDown {
            let apple = AppleBacklight.accepts(display.id)
            let options = BrightnessOptions.load(display.uuid, apple: apple)
            return try await backlightKeys.adjustCombined(display, delta: delta, options: options) {
                try await DisplayHardware.backlight(for: display.id)
            } software: {
                ColorController.shared.brightness(for: display.id)
            } write: { next in
                guard BrightnessOptions.load(display.uuid, apple: apple) == options else {
                    throw AdvancedDisplayError("组合亮度设置已变化，请重试。")
                }
                try await setCombined(next, on: display, options: options)
            }
        }
        return try await backlightKeys.adjust(display, delta: delta) {
            try await DisplayHardware.brightness(for: display.id)
        } write: { next in
            guard screens.contains(where: { $0.id == display.id && $0.uuid == display.uuid }) else {
                throw HardwareError.noDevice
            }
            try await setLevel(next, feature: .brightness, on: display.id, synchronize: synchronize)
        }
    }

    var previewingSettings: Bool {
        trial.pending || DisplayTrial.shared.busy || LayoutSession.shared.deadline != nil ||
            ColorController.shared.trialID != nil
    }

    func previewProfile(_ choice: ProfileQuickChoice, on display: DisplayInfo) async throws {
        try await ColorController.shared.previewFavorite(choice, on: display, blocked: {
            self.previewingSettings
        })
    }

    private func changeProfile(_ choice: ProfileQuickChoice) {
        let pointer = pointerScreen
        guard let display = screens.first(where: { $0.id == pointer }) else {
            ShortcutController.shared.showFeedback(symbol: "paintpalette", title: "指针所在屏幕不可用", value: nil)
            return
        }
        Task {
            do {
                try await previewProfile(choice, on: display)
            } catch {
                ShortcutController.shared.showFeedback(symbol: "paintpalette", title: error.localizedDescription,
                                                       value: nil, displayID: display.id)
            }
        }
    }

    // MARK: - 按住快捷键只更新提示，松开后再查一次桌面。指针移动不改变已选屏幕。
    private func stepScale(_ action: ShortcutAction) {
        let pointer = pointerScreen
        guard !previewingSettings, let screen = screens.first(where: { $0.id == pointer }) else {
            scalePreview.cancel()
            ShortcutController.shared.showFeedback(symbol: "display", title: "当前无法连续选档", value: nil)
            return
        }
        scalePreview.press(action, screen: screen, unit: .load(screen.uuid), limits: .load(screen.uuid)) { pick in
            let title = pick.scale.label(pick.mode)
            ShortcutController.shared.showFeedback(symbol: "display", title: title, value: nil, displayID: pick.display.id)
        }
    }

    private func releaseScale(_ action: ShortcutAction) {
        scalePreview.release(action) { [weak self] pick in
            guard let self, !previewingSettings, ShortcutController.shared.recording == nil else { return }
            let latest = DisplayCatalog.screens()
            guard let display = pick.target(in: latest, unit: .load(pick.display.uuid), limits: .load(pick.display.uuid)),
                  ModeRecovery.canApply(display, among: latest) else {
                ShortcutController.shared.showFeedback(symbol: "display", title: "桌面已变化，已取消选档", value: nil)
                return
            }
            previewMode(pick.mode, on: display)
        }
    }

    private func previewMode(_ mode: DisplayMode, on display: DisplayInfo) {
        show(.screen(display.id))
        trial.preview(mode, on: display)
        if trial.pending {
            let title = mode.sameScale(as: display.current) ? mode.rate : mode.title
            ShortcutController.shared.showFeedback(symbol: "display", title: title, value: nil, displayID: display.id)
        }
    }

    private func changeScreen(_ action: ShortcutAction) {
        let shortcuts = ShortcutController.shared
        guard !previewingSettings else {
            shortcuts.showFeedback(symbol: "clock", title: "请先完成当前显示调整", value: nil)
            return
        }
        switch ScreenShortcut.resolve(action, screens: screens, pointer: pointerScreen,
                                      favorites: favorites, previous: trial.previous) {
        case let .preview(display, mode):
            previewMode(mode, on: display)
        case .sleep:
            DisplayTrial.requestDisplaySleep { error in
                if let error {
                    shortcuts.showFeedback(symbol: "exclamationmark.triangle", title: error, value: nil)
                }
            }
        case let .unavailable(message):
            shortcuts.showFeedback(symbol: "display", title: message, value: nil)
        }
    }

    func show(_ destination: Page) {
        page = destination
        openWindow?()
    }

    func perform(_ action: ShortcutAction) {
        if !action.stepsThroughScale { scalePreview.cancel() }
        let shortcuts = ShortcutController.shared
        switch action.standardAction {
        case .scaleForward, .scaleBackward: stepScale(action)
        case .showWindow: openWindow?()
        case .openTiling: show(.tiling)
        case .openLauncher: show(.launcher)
        case .openPixel: show(.pixel)
        case .openBattery: show(.battery)
        case .toggleAwake:
            let session = AwakeSession.shared
            if session.temporary == nil { session.start(.displays, for: .hour) }
            else { session.endTemporary() }
            shortcuts.showFeedback(symbol: session.active == nil ? "cup.and.saucer" : "cup.and.saucer.fill",
                                   title: session.error ?? session.status, value: nil)
        case .openActivity: show(.activity)
        case .openTextScan: show(.textScan)
        case .openImageExport: show(.imageExport)
        case .openPlainText: show(.plainText)
        case .openQRCode: show(.qrCode)
        case .openCapture: show(.capture)
        case .restore:
            restore()
            shortcuts.showFeedback(symbol: "arrow.uturn.backward", title: "已还原临时调节", value: nil)
        case .volumeUp, .volumeDown, .mute:
            changeVolume(action)
        case .panelUp, .panelDown, .backlightUp, .backlightDown, .brighter, .dimmer, .combinedUp, .combinedDown:
            changeBrightness(action)
        case .largerText, .moreSpace, .previousFavorite, .nextFavorite, .toggleHiDPI,
             .refreshRateUp, .refreshRateDown, .sleepDisplays, .defaultMode, .nativeMode, .nativeHiDPI,
             .lastMode, .mode1, .mode2, .mode3, .mode4, .mode5:
            changeScreen(action)
        default:
            if let choice = action.profileChoice {
                changeProfile(choice)
            } else if let capture = action.captureAction {
                closePopover?()
                CaptureController.shared.run(capture)
            } else if let pair = action.windowPair {
                let tiler = WindowTiler.shared
                if WindowAccess.trusted, let apps = tiler.appPair {
                    tiler.applyPair(pair, expected: apps, feedback: true)
                } else { show(.tiling) }
            } else if let tile = action.windowTile {
                if WindowAccess.trusted { WindowTiler.shared.apply(tile, feedback: true) }
                else { show(.tiling) }
            }
        }
    }
}
