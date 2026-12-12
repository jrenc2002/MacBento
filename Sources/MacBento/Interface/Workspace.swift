/**
 * [INPUT]: 读取 AppKit 屏幕变化和铰链状态，向虚拟屏关联和模拟合盖分发桌面变更。ScreenShortcut 按指针选屏。
 * [OUTPUT]: Workspace 按后台偏好决定启动时机。区分活动桌面和缺席的内建屏，路由设备、窗口和工具快捷键。
 * [POS]: 应用级状态只保留一个实例。快捷键复用模式试用和显示器睡眠请求，避开正在试用的布局和高级设置。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import Combine

enum Page: Hashable {
    case tools, screen(CGDirectDisplayID)
    case layout, groups, virtual, stream, audio, shortcuts, network
    case tiling, launcher, pixel, battery, capture, textScan, activity
}

@MainActor
final class Workspace: ObservableObject {
    // 只检查已有启动配置。若用户保存过虚拟屏或热键，继续由各模块解析和恢复。
    static func needsLaunch(menuOnly: Bool, defaults: UserDefaults) -> Bool {
        !menuOnly || defaults.bool(forKey: LidModeController.preference)
            || defaults.string(forKey: LayoutProtection.selectionKey) != nil
            || defaults.data(forKey: VirtualStore.key) != nil
            || defaults.data(forKey: ShortcutController.bindingsKey) != nil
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
    let lidMode = LidModeController()
    let backlightChanges = PassthroughSubject<CGDirectDisplayID, Never>()
    private let backlightKeys = BacklightKeys()
    private var changes: AnyCancellable?
    private var started = false
    var openWindow: (() -> Void)?
    var closePopover: (() -> Void)?

    init() {
        refresh()
        changes = NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .debounce(for: .milliseconds(250), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
    }

    func start() {
        guard !started else { return }
        started = true
        lidMode.isPreviewing = { [weak self] in
            self?.trial.pending == true || LayoutSession.shared.deadline != nil
        }
        lidMode.onChange = { [weak self] in self?.refreshPanel() }
        lidMode.start()
        VirtualStore.shared.restore(screens: screens)
        LayoutSession.shared.startProtection { [weak self] in
            self?.trial.pending == true || DisplayTrial.shared.busy
        }
        WindowTiler.shared.start()
        ShortcutController.shared.start { [weak self] in self?.perform($0) }
    }

    func refresh() {
        let previous = missingPanel?.target
        screens = DisplayCatalog.screens()
        if started { VirtualStore.shared.update(screens: screens) }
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
        var saved = favorites[display.uuid] ?? []
        let key = (mode ?? display.current).id
        if !saved.insert(key).inserted { saved.remove(key) }
        favorites[display.uuid] = saved
        UserDefaults.standard.set(Array(saved), forKey: display.favoriteKey)
    }

    func restore() {
        trial.revert()
        ColorController.shared.restoreAll()
    }

    private var pointerScreen: CGDirectDisplayID? {
        let point = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(point) }
        return screen?.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID
    }

    private func changeBacklight(_ action: ShortcutAction) {
        let feedback = ShortcutController.shared
        guard let display = BacklightKeys.target(action, screens: screens, pointer: pointerScreen) else {
            if (action == .panelUp || action == .panelDown), let missingPanel {
                page = .screen(missingPanel.target.id)
                openWindow?()
            }
            feedback.showFeedback(symbol: "display", title: "目标屏幕不可用", value: nil)
            return
        }
        Task {
            do {
                let up = action == .backlightUp || action == .panelUp
                let level = try await backlightKeys.adjust(display, up: up) {
                    try await DisplayHardware.brightness(for: display.id)
                } write: { next in
                    guard screens.contains(where: { $0.id == display.id && $0.uuid == display.uuid }) else {
                        throw HardwareError.noDevice
                    }
                    try await setLevel(next, feature: .brightness, on: display.id)
                }
                if let level {
                    feedback.showFeedback(symbol: "sun.max.fill", title: display.name, value: level)
                }
            } catch {
                feedback.showFeedback(symbol: "exclamationmark.triangle", title: error.localizedDescription, value: nil)
            }
        }
    }

    private func changeScreen(_ action: ShortcutAction) {
        let shortcuts = ShortcutController.shared
        guard !trial.pending, !DisplayTrial.shared.busy, LayoutSession.shared.deadline == nil else {
            shortcuts.showFeedback(symbol: "clock", title: "请先完成当前显示调整", value: nil)
            return
        }
        switch ScreenShortcut.resolve(action, screens: screens, pointer: pointerScreen, favorites: favorites) {
        case let .preview(display, mode):
            page = .screen(display.id)
            openWindow?()
            trial.preview(mode, on: display)
            if trial.pending {
                let title = mode.sameScale(as: display.current) ? mode.rate : mode.title
                shortcuts.showFeedback(symbol: "display", title: title, value: nil)
            }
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
        let shortcuts = ShortcutController.shared
        switch action {
        case .showWindow: openWindow?()
        case .openTiling: show(.tiling)
        case .openLauncher: show(.launcher)
        case .openPixel: show(.pixel)
        case .openBattery: show(.battery)
        case .openActivity: show(.activity)
        case .openTextScan: show(.textScan)
        case .openCapture: show(.capture)
        case .restore:
            restore()
            shortcuts.showFeedback(symbol: "arrow.uturn.backward", title: "已还原临时调节", value: nil)
        case .volumeUp, .volumeDown, .mute:
            let audio = AudioController.shared
            if action == .mute { audio.toggleMute() }
            else { audio.adjustVolume(by: action == .volumeUp ? 0.0625 : -0.0625) }
            shortcuts.showFeedback(symbol: audio.muted == true ? "speaker.slash.fill" : "speaker.wave.2.fill",
                                   title: audio.warning ?? audio.outputName, value: audio.volume)
        case .panelUp, .panelDown, .backlightUp, .backlightDown:
            changeBacklight(action)
        case .largerText, .moreSpace, .previousFavorite, .nextFavorite, .toggleHiDPI,
             .refreshRateUp, .refreshRateDown, .sleepDisplays:
            changeScreen(action)
        case .brighter, .dimmer:
            let id = pointerScreen
            guard let display = screens.first(where: { $0.id == id }) ?? screens.first else { return }
            let old = ColorController.shared.brightness(for: display.id)
            let value = min(1, max(0, old + (action == .brighter ? 0.0625 : -0.0625)))
            dim(display, to: value)
            shortcuts.showFeedback(symbol: "sun.max.fill", title: display.name, value: value)
        default:
            if let capture = action.captureAction {
                closePopover?()
                CaptureController.shared.run(capture)
            } else if let tile = action.windowTile {
                if WindowAccess.trusted { WindowTiler.shared.apply(tile, feedback: true) }
                else { show(.tiling) }
            }
        }
    }
}
