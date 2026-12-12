/**
 * [INPUT]: AppKit 提供屏幕和窗口生命周期，ToneCurve 与 ProfileSelection 读写显示状态。
 * [OUTPUT]: ColorController.shared 让菜单和色彩面板共用每块屏幕的临时调节。
 * [POS]: Color 的主线程状态源。遮罩独立于校色曲线，退出时保留用户明确选择的 ICC。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import ColorSync
import Combine

@MainActor
final class ColorController: ObservableObject {
    static let shared = ColorController()

    private struct Session {
        let uuid: CFUUID?
        var brightness = 1.0
        var shade: NSPanel?
        var settings = ToneSettings()
        var original: ToneCurve?
        var previousProfile: ProfileSelection?
    }

    @Published private var sessions: [CGDirectDisplayID: Session] = [:]
    @Published private(set) var warnings: [CGDirectDisplayID: String] = [:]
    private var screenChanges: AnyCancellable?

    private init() {
        screenChanges = NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in
                Task { @MainActor in self?.refreshScreens() }
            }
    }

    func brightness(for id: CGDirectDisplayID) -> Double { sessions[id]?.brightness ?? 1 }
    func settings(for id: CGDirectDisplayID) -> ToneSettings { sessions[id]?.settings ?? ToneSettings() }
    func previousProfile(for id: CGDirectDisplayID) -> ProfileSelection? { sessions[id]?.previousProfile }

    nonisolated static func shadeOpacity(_ brightness: Double) -> Double {
        // 最暗时保留一成画面，用户仍可找到还原按钮。
        guard brightness.isFinite else { return 0 }
        return 0.9 * (1 - min(1, max(0, brightness)))
    }

    func setBrightness(_ value: Double, for id: CGDirectDisplayID) {
        guard value.isFinite else { return }
        var session = session(for: id)
        let brightness = min(1, max(0, value))
        if brightness == 1 {
            session.shade?.orderOut(nil)
            session.shade = nil
        } else {
            guard let screen = screen(for: id) else {
                warnings[id] = "此屏幕没有独立桌面，无法单独调暗。"
                return
            }
            let shade = session.shade ?? makeShade(for: screen)
            shade.alphaValue = Self.shadeOpacity(brightness)
            if !shade.isVisible { shade.orderFrontRegardless() }
            session.shade = shade
        }
        session.brightness = brightness
        sessions[id] = session
        warnings[id] = nil
    }

    @discardableResult
    func apply(_ settings: ToneSettings, to id: CGDirectDisplayID) -> Bool {
        var session = session(for: id)
        if settings == session.settings { return true }
        guard let original = session.original ?? ToneCurve.read(id),
              original.applying(settings).write(id) else {
            warnings[id] = "系统未能写入此屏幕的校色曲线。软件调光仍可单独使用。"
            return false
        }
        session.original = settings == ToneSettings() ? nil : original
        session.settings = settings
        sessions[id] = session
        warnings[id] = nil
        return true
    }

    func select(_ profile: ProfileSelection, for id: CGDirectDisplayID) {
        guard let current = ProfileSelection.read(id) else {
            warnings[id] = "系统未提供当前色彩配置，无法切换。"
            return
        }
        guard current != profile else { return }
        // 新配置会加载新的曲线，先释放旧曲线的还原点。
        let oldSettings = settings(for: id)
        guard apply(ToneSettings(), to: id) else { return }
        guard profile.write(id) else {
            if apply(oldSettings, to: id) { warnings[id] = "系统拒绝切换配置，请检查配置文件。" }
            return
        }
        var session = session(for: id)
        session.previousProfile = current
        sessions[id] = session
        warnings[id] = nil
    }

    func reset(_ id: CGDirectDisplayID) {
        setBrightness(1, for: id)
        apply(ToneSettings(), to: id)
    }

    func restoreAll() {
        for id in Array(sessions.keys) {
            reset(id)
            if sessions[id]?.original == nil { sessions[id] = nil }
        }
    }

    // MARK: - 屏幕变化

    private func session(for id: CGDirectDisplayID) -> Session {
        let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue()
        if let session = sessions[id] {
            if session.uuid == uuid { return session }
            session.shade?.orderOut(nil)
            sessions[id] = nil
        }
        return Session(uuid: uuid)
    }

    private func screen(for id: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first { $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID == id }
    }

    private func refreshScreens() {
        for id in Array(sessions.keys) {
            guard CGDisplayIsOnline(id) != 0 else {
                sessions.removeValue(forKey: id)?.shade?.orderOut(nil)
                warnings[id] = nil
                continue
            }
            let session = session(for: id)
            if let screen = screen(for: id) {
                session.shade?.setFrame(screen.frame, display: true)
            } else if session.shade != nil {
                setBrightness(1, for: id)
            }
        }
    }

    private func makeShade(for screen: NSScreen) -> NSPanel {
        let panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.setFrame(screen.frame, display: false)
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.isExcludedFromWindowsMenu = true
        panel.hasShadow = false
        panel.isOpaque = false
        panel.backgroundColor = .black
        panel.animationBehavior = .none
        return panel
    }
}
