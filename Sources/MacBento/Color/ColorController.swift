/**
 * [INPUT]: ModeRecovery 复核指向的桌面。ProfileQuickChoice 解析收藏。ToneCurve 与 ProfileSelection 读写显示状态。
 * [OUTPUT]: ColorController.shared 按屏暂停曲线，限时试用 ICC。菜单和按键可试用指定或相邻收藏。截屏时可隐藏调光遮罩。
 * [POS]: Color 的主线程状态源。独立确认窗和色彩页共用连续时钟与原配置。退出时按 UUID 核对试用并撤回。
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
    private var preview: (uuid: CFUUID, trial: ProfileTrial)?
    private var quickLookup: UUID?
    private var confirmation: NSPanel?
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
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue(),
              let current = ProfileSelection.read(uuid: uuid) else {
            warnings[id] = "系统未提供当前色彩配置，无法切换。"
            return
        }
        guard !current.matches(profile) else { return }
        apply(profile, replacing: current, for: id, uuid: uuid)
    }

    private func apply(_ profile: ProfileSelection, replacing current: ProfileSelection,
                       for id: CGDirectDisplayID, uuid: CFUUID) {
        // 新配置会加载新的曲线，先释放旧曲线的还原点。
        let old = session(for: id).adjustment
        guard update(ToneAdjustment(), for: id) else { return }
        guard DisplayCatalog.isOnline(id), CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() == uuid,
              ProfileSelection.read(uuid: uuid)?.matches(current) == true else {
            warnings[id] = ProfileQuickChoice.Issue.changed.localizedDescription
            return
        }
        guard profile.write(uuid: uuid) else {
            if update(old, for: id) { warnings[id] = "系统拒绝切换配置，请检查配置文件。" }
            return
        }
        var session = session(for: id)
        session.previousProfile = current
        sessions[id] = session
        warnings[id] = nil
    }

    // MARK: - 快捷入口只在有收藏时扫描系统配置。枚举期间不跟随指针改选目标。

    func previewFavorite(_ choice: ProfileQuickChoice, on display: DisplayInfo,
                         blocked: () -> Bool = { false }) async throws {
        guard quickLookup == nil else { throw ProfileQuickChoice.Issue.busy }
        let token = UUID()
        quickLookup = token
        defer { if quickLookup == token { quickLookup = nil } }
        let result = try await choice.prepare(in: ProfileFavorites(displayUUID: display.uuid), blocked: {
            self.trialID != nil || blocked()
        }, source: {
            guard self.quickLookup == token,
                  ModeRecovery.canApply(display, among: DisplayCatalog.screens(includeModes: false)),
                  let uuid = CGDisplayCreateUUIDFromDisplayID(display.id)?.takeRetainedValue(),
                  CFUUIDCreateString(nil, uuid) as String == display.uuid,
                  let original = ProfileSelection.details(uuid: uuid) else { return nil }
            return .init(selection: original.selection, file: original.url)
        }, installed: {
            await Task.detached(priority: .userInitiated) { DisplayProfile.installed() }.value
        })
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(display.id)?.takeRetainedValue(),
              CFUUIDCreateString(nil, uuid) as String == display.uuid else { throw ProfileQuickChoice.Issue.changed }
        try tryProfile(.custom(result.profile.id), replacing: result.original, for: display.id, uuid: uuid)
        guard trialID == display.id else {
            throw AdvancedDisplayError(warnings[display.id] ?? "未能试用收藏的色彩配置。")
        }
        confirmation = ProfileQuickConfirmation(displayName: display.name, profileName: result.profile.name).present()
    }

    // MARK: - 仅在用户明确选择试用后切换。关闭面板不取消计时。

    func tryProfile(_ profile: ProfileSelection, replacing original: ProfileSelection,
                    for id: CGDirectDisplayID, uuid: CFUUID) throws {
        guard trialID == nil, DisplayCatalog.isOnline(id), CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() == uuid,
              ProfileSelection.read(uuid: uuid)?.matches(original) == true else { throw RetouchProfile.Issue.changed }
        guard original.isReadable else { throw ProfileFavorites.Issue.cannotRestore }
        guard !profile.matches(original) else { return }
        apply(profile, replacing: original, for: id, uuid: uuid)
        guard warnings[id] == nil else { return }
        let end = ContinuousClock.now.advanced(by: .seconds(ProfileTrial.duration))
        preview = (uuid, ProfileTrial(original: original, candidate: profile, deadline: end))
        trialID = id
        seconds = ProfileTrial.duration
        timer = Task { [weak self] in
            for value in (0..<ProfileTrial.duration).reversed() {
                do {
                    try await Task.sleep(until: end.advanced(by: .seconds(-value)), clock: .continuous)
                } catch { return }
                guard let self, !Task.isCancelled else { return }
                if value == 0 || .now >= end {
                    self.finishTrial(keep: false)
                    return
                }
                self.seconds = value
            }
        }
    }

    func finishTrial(keep: Bool) {
        guard let id = trialID, let preview else { return }
        timer?.cancel()
        timer = nil
        confirmation?.close()
        confirmation = nil
        self.preview = nil
        trialID = nil
        seconds = 0
        let sameScreen = DisplayCatalog.isOnline(id) && CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() == preview.uuid
        let current = ProfileSelection.read(uuid: preview.uuid)
        switch preview.trial.decision(keep: keep, sameScreen: sameScreen, current: current) {
        case .leave: break
        case .unknown:
            if sameScreen { warnings[id] = "无法核实当前配置，请在系统设置中检查色彩描述文件。" }
        case .restore(let profile):
            // 即使系统重新分配编号，也只向原 UUID 发还原请求。
            let restored = profile.write(uuid: preview.uuid)
            guard sameScreen else { return }
            if !restored {
                warnings[id] = "未能恢复原配置，请在系统设置中选择原色彩描述文件。"
            } else if profile != preview.trial.original {
                warnings[id] = "原配置文件已移除，已恢复出厂配置。"
            }
        }
    }

    func reset(_ id: CGDirectDisplayID) {
        setBrightness(1, for: id)
        update(ToneAdjustment(), for: id)
    }

    func restoreAll() {
        quickLookup = nil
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
        quickLookup = nil
        if let id = trialID, let preview,
           !DisplayCatalog.isOnline(id) || CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() != preview.uuid {
            finishTrial(keep: false)
        }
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
