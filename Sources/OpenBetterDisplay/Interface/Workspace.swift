/**
 * [INPUT]: AppKit 发送屏幕变化，VirtualStore 按实体屏在线状态选择连接，快捷键、菜单和窗口请求切换显示设置。
 * [OUTPUT]: Workspace 分开保管活动桌面与未显示的内建屏，统一分派导航和快捷动作。
 * [POS]: 应用级状态只保留一个实例。启动布局保护时避开模式与高级选项试用。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import Combine

enum Page: Hashable {
    case screen(CGDirectDisplayID)
    case layout, groups, virtual, stream, audio, shortcuts, network
}

@MainActor
final class Workspace: ObservableObject {
    @Published var screens = [DisplayInfo]()
    @Published private(set) var missingPanel: BuiltInRecovery?
    @Published var page: Page?
    @Published var favorites = [String: Set<String>]()
    @Published var groups = DisplayGroup.load(from: .standard) {
        didSet {
            if let data = try? JSONEncoder().encode(groups) {
                UserDefaults.standard.set(data, forKey: DisplayGroup.key)
            }
        }
    }
    let trial = ModeTrial()
    private var changes: AnyCancellable?
    private var started = false
    var openWindow: (() -> Void)?

    init() {
        refresh()
        changes = NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .debounce(for: .milliseconds(250), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
    }

    func start() {
        guard !started else { return }
        started = true
        VirtualStore.shared.restore(screens: screens)
        LayoutSession.shared.startProtection { [weak self] in
            self?.trial.pending == true || DisplayTrial.shared.busy
        }
        ShortcutController.shared.start { [weak self] in self?.perform($0) }
    }

    func refresh() {
        let previous = missingPanel?.target
        screens = DisplayCatalog.screens()
        if started { VirtualStore.shared.update(screens: screens) }
        missingPanel = AdvancedDisplayAPI.missingBuiltIn(among: screens)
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
        if page == nil { page = screens.first.map { .screen($0.id) } ?? .virtual }
    }

    func toggleFavorite(_ display: DisplayInfo) {
        var saved = favorites[display.uuid] ?? []
        if !saved.insert(display.current.id).inserted { saved.remove(display.current.id) }
        favorites[display.uuid] = saved
        UserDefaults.standard.set(Array(saved), forKey: display.favoriteKey)
    }

    func restore() {
        trial.revert()
        ColorController.shared.restoreAll()
    }

    func perform(_ action: ShortcutAction) {
        let shortcuts = ShortcutController.shared
        switch action {
        case .showWindow: openWindow?()
        case .restore:
            restore()
            shortcuts.showFeedback(symbol: "arrow.uturn.backward", title: "已还原临时调节", value: nil)
        case .volumeUp, .volumeDown, .mute:
            let audio = AudioController.shared
            if action == .mute { audio.toggleMute() }
            else { audio.adjustVolume(by: action == .volumeUp ? 0.0625 : -0.0625) }
            shortcuts.showFeedback(symbol: audio.muted == true ? "speaker.slash.fill" : "speaker.wave.2.fill",
                                   title: audio.errorMessage ?? audio.outputName, value: audio.volume)
        case .brighter, .dimmer, .largerText, .moreSpace:
            let pointer = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
            let id = pointer?.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID
            guard let display = screens.first(where: { $0.id == id }) ?? screens.first else { return }
            if action == .brighter || action == .dimmer {
                let old = ColorController.shared.brightness(for: display.id)
                let value = min(1, max(0, old + (action == .brighter ? 0.0625 : -0.0625)))
                dim(display, to: value)
                shortcuts.showFeedback(symbol: "sun.max.fill", title: display.name, value: value)
            } else {
                let choices = display.scaleSteps
                guard let i = choices.firstIndex(of: display.current) else { return }
                let next = i + (action == .moreSpace ? 1 : -1)
                guard choices.indices.contains(next) else { return }
                page = .screen(display.id)
                openWindow?()
                trial.preview(choices[next], on: display)
            }
        }
    }
}
