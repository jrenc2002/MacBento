/**
 * [INPUT]: DisplayCatalog 核实在线状态。AppKit 提供屏幕和窗口生命周期，ToneCurve 与 ProfileSelection 读写显示状态。
 * [OUTPUT]: ColorController.shared 共享调节状态，按屏暂停曲线，限时试用 ICC。静态截屏时可暂时隐藏调光遮罩。
 * [POS]: Color 的主线程状态源。跨窗口保留试用计时，退出时还原未确认的配置。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import ColorSync
import Combine

// MARK: - 只暂停窗口显示。截屏结束时重新读取当前遮罩，不回写旧的亮度或设备列表。
@MainActor
final class ShadeVisibility {
    private(set) var hidden = false

    func whileHidden<T>(refresh: () -> Void, operation: () async throws -> T) async rethrows -> T {
        hidden = true
        refresh()
        defer {
            hidden = false
            refresh()
        }
        return try await operation()
    }
}

@MainActor
final class ColorController: ObservableObject {
    static let shared = ColorController()

    private struct Session {
        let uuid: CFUUID?
        var brightness = 1.0
        var shade: NSPanel?
        var adjustment = ToneAdjustment()
        var original: ToneCurve?
        var previousProfile: ProfileSelection?
    }

    @Published private var sessions: [CGDirectDisplayID: Session] = [:]
    @Published private(set) var warnings: [CGDirectDisplayID: String] = [:]
    @Published private(set) var trialID: CGDirectDisplayID?
    @Published private(set) var seconds = 0
    private var preview: (uuid: CFUUID, original: ProfileSelection, candidate: ProfileSelection)?
    private var timer: Task<Void, Never>?
    private var screenChanges: AnyCancellable?
    private let shades = ShadeVisibility()

    private init() {
        screenChanges = NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in
                Task { @MainActor in self?.refreshScreens() }
            }
    }

    func brightness(for id: CGDirectDisplayID) -> Double { sessions[id]?.brightness ?? 1 }
    func settings(for id: CGDirectDisplayID) -> ToneSettings { sessions[id]?.adjustment.settings ?? ToneSettings() }
    func isSuspended(for id: CGDirectDisplayID) -> Bool { sessions[id]?.adjustment.suspended ?? false }
    func previousProfile(for id: CGDirectDisplayID) -> ProfileSelection? { sessions[id]?.previousProfile }

    nonisolated static func shadeOpacity(_ brightness: Double) -> Double {
        // 最暗时保留一成画面，用户仍可找到还原按钮。
        guard brightness.isFinite else { return 0 }
        return 0.9 * (1 - min(1, max(0, brightness)))
    }

    func withHiddenShades<T>(_ capture: () async throws -> T) async rethrows -> T {
        try await shades.whileHidden(refresh: {
            for session in sessions.values {
                if let shade = session.shade { updateVisibility(of: shade) }
            }
        }, operation: capture)
    }

    private func updateVisibility(of shade: NSPanel) {
        if shades.hidden {
            if shade.isVisible { shade.orderOut(nil) }
        } else if !shade.isVisible {
            shade.orderFrontRegardless()
        }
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
            updateVisibility(of: shade)
            session.shade = shade
        }
        session.brightness = brightness
        sessions[id] = session
        warnings[id] = nil
    }

    @discardableResult
    func apply(_ settings: ToneSettings, to id: CGDirectDisplayID) -> Bool {
        update(ToneAdjustment(settings: settings, suspended: isSuspended(for: id)), for: id)
    }

    @discardableResult
    func setSuspended(_ suspended: Bool, for id: CGDirectDisplayID) -> Bool {
        update(ToneAdjustment(settings: settings(for: id), suspended: suspended), for: id)
    }

    @discardableResult
    private func update(_ adjustment: ToneAdjustment, for id: CGDirectDisplayID) -> Bool {
        var session = session(for: id)
        if adjustment == session.adjustment { return true }
        // 暂停后允许组内其他屏幕同步参数。继续时重新读取当前配置的原始曲线。
        if adjustment.effective != session.adjustment.effective {
            guard let original = session.original ?? ToneCurve.read(id),
                  original.applying(adjustment.effective).write(id) else {
                warnings[id] = "系统未能写入此屏幕的校色曲线。软件调光仍可单独使用。"
                return false
            }
            session.original = adjustment.effective == ToneSettings() ? nil : original
        }
        session.adjustment = adjustment
        sessions[id] = session
        warnings[id] = nil
        return true
    }

    func select(_ profile: ProfileSelection, for id: CGDirectDisplayID) {
        guard trialID != id else { return }
        guard let current = ProfileSelection.read(id) else {
            warnings[id] = "系统未提供当前色彩配置，无法切换。"
            return
        }
        guard !current.matches(profile) else { return }
        // 新配置会加载新的曲线，先释放旧曲线的还原点。
        let old = session(for: id).adjustment
        guard update(ToneAdjustment(), for: id) else { return }
        guard profile.write(id) else {
            if update(old, for: id) { warnings[id] = "系统拒绝切换配置，请检查配置文件。" }
            return
        }
        var session = session(for: id)
        session.previousProfile = current
        sessions[id] = session
        warnings[id] = nil
    }

    // MARK: - 仅在用户明确选择试用后切换。关闭面板不取消计时。

    func tryProfile(_ profile: ProfileSelection, replacing original: ProfileSelection,
                    for id: CGDirectDisplayID, uuid: CFUUID) throws {
        guard trialID == nil, CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() == uuid,
              ProfileSelection.read(id)?.matches(original) == true else { throw RetouchProfile.Issue.changed }
        guard original.isReadable else { throw ProfileFavorites.Issue.cannotRestore }
        guard !profile.matches(original) else { return }
        select(profile, for: id)
        guard warnings[id] == nil else { return }
        preview = (uuid, original, profile)
        trialID = id
        seconds = 15
        timer = Task { [weak self] in
            for _ in 0..<15 {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard let self, !Task.isCancelled else { return }
                self.seconds -= 1
            }
            self?.finishTrial(keep: false)
        }
    }

    func finishTrial(keep: Bool) {
        guard let id = trialID, let preview else { return }
        timer?.cancel()
        timer = nil
        self.preview = nil
        trialID = nil
        seconds = 0
        guard !keep else { return }
        // 用户已从系统设置切到第三份配置时，保留用户的新选择。
        if let current = ProfileSelection.read(uuid: preview.uuid), !current.matches(preview.candidate) { return }
        if !preview.original.isReadable && ProfileSelection.factory.write(uuid: preview.uuid) {
            warnings[id] = "原配置文件已移除，已恢复出厂配置。"
        } else if !preview.original.write(uuid: preview.uuid) {
            warnings[id] = "未能恢复原配置，请在系统设置中选择原色彩描述文件。"
        }
    }

    func reset(_ id: CGDirectDisplayID) {
        setBrightness(1, for: id)
        update(ToneAdjustment(), for: id)
    }

    func restoreAll() {
        finishTrial(keep: false)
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
            guard DisplayCatalog.isOnline(id) else {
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
