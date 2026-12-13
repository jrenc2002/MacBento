/**
 * [INPUT]: 依赖 CoreGraphics 配置事务、ColorSync 设备 UUID 和 LayoutProtection 系统通知。
 * [OUTPUT]: LayoutSession 载入方案只改草稿。重命名沿用原保护，删除选中项时停用。手动和自动恢复共用试用及撤销路径。
 * [POS]: Layout 与系统之间的写入边界。仅确认操作可把布局保留到注销。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import ColorSync

private enum LayoutFailure: LocalizedError {
    case changed, invalid, system(CGError)

    var errorDescription: String? {
        switch self {
        case .changed: return "屏幕已变更。请先重新读取布局。"
        case .invalid: return "无法识别屏幕位置或镜像来源。"
        case .system(let error): return "macOS 无法配置显示器（\(error.rawValue)）。"
        }
    }

    static func check(_ result: CGError) throws {
        if result != .success { throw LayoutFailure.system(result) }
    }
}

// ---- 系统适配 ----
@MainActor
struct LayoutBackend {
    let read: () throws -> LayoutDraft
    let write: (LayoutDraft, CGConfigureOption) throws -> Void

    static let system = LayoutBackend(read: readSystem, write: apply)

    private static func readSystem() throws -> LayoutDraft {
        var count: UInt32 = 0
        try LayoutFailure.check(CGGetOnlineDisplayList(0, nil, &count))
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        try LayoutFailure.check(CGGetOnlineDisplayList(count, &ids, &count))
        let names = NSScreen.screens
        let screens = ids.prefix(Int(count)).sorted().map { id -> LayoutScreen in
            let source = CGDisplayMirrorsDisplay(id)
            let key = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue()
            let screen = names.first { ($0.deviceDescription[.init("NSScreenNumber")] as? NSNumber)?.uint32Value == id }
            let name = screen?.localizedName ?? (CGDisplayIsBuiltin(id) != 0 ? "内建显示器" : "显示器 \(id)")
            var frame = CGDisplayBounds(id)
            if frame.isEmpty && source != 0 { frame = CGDisplayBounds(source) }
            return LayoutScreen(
                id: id, uuid: key.map { CFUUIDCreateString(nil, $0) as String },
                name: name, frame: frame, mirror: source == 0 ? nil : source,
                locked: CGDisplayIsAlwaysInMirrorSet(id) != 0
            )
        }
        return LayoutDraft(screens: screens, main: CGMainDisplayID())
    }

    private static func apply(_ draft: LayoutDraft, scope: CGConfigureOption) throws {
        guard draft.isValid else { throw LayoutFailure.invalid }
        var config: CGDisplayConfigRef?
        try LayoutFailure.check(CGBeginDisplayConfiguration(&config))
        do {
            // 先解除旧镜像。写入镜像副屏的位置会使它退出镜像组。
            for screen in draft.screens where !screen.locked {
                let old = CGDisplayMirrorsDisplay(screen.id)
                if old != 0 && old != screen.mirror {
                    try LayoutFailure.check(CGConfigureDisplayMirrorOfDisplay(config, screen.id, 0))
                }
            }
            for desktop in draft.desktops {
                let origin = desktop.frame.origin
                try LayoutFailure.check(CGConfigureDisplayOrigin(config, desktop.id, Int32(origin.x), Int32(origin.y)))
            }
            for screen in draft.screens where !screen.locked {
                if let source = screen.mirror {
                    try LayoutFailure.check(CGConfigureDisplayMirrorOfDisplay(config, screen.id, source))
                }
            }
        } catch {
            CGCancelDisplayConfiguration(config)
            throw error
        }
        try LayoutFailure.check(CGCompleteDisplayConfiguration(config, scope))
    }
}

// ---- 试用与回退 ----
@MainActor
final class LayoutSession: ObservableObject {
    static let shared = LayoutSession(backend: .system, defaults: .standard)
    @Published var draft = LayoutDraft(screens: [], main: 0)
    @Published private(set) var deadline: Date?
    @Published var message: String?
    @Published private(set) var protectedPreset: LayoutPreset?
    @Published private(set) var automatic = false
    private var original = LayoutDraft(screens: [], main: 0)
    private var timeout: Task<Void, Never>?
    private let backend: LayoutBackend
    private let defaults: UserDefaults?
    private var protection: LayoutProtection?
    private var pendingCheck: Task<Void, Never>?
    private var otherTrial: () -> Bool = { false }

    init(backend: LayoutBackend, defaults: UserDefaults? = nil) {
        self.backend = backend
        self.defaults = defaults
    }

    var modified: Bool { draft != original }

    func loadDraft(_ preset: LayoutPreset) {
        guard deadline == nil else { return }
        guard let restored = preset.restoring(on: draft) else {
            message = "显示器不匹配。请先重新读取布局。"
            return
        }
        draft = restored
        message = nil
    }

    // 改名不触发重新保护，也不安排新的自动试用。
    func updateProtection(afterEditing presets: [LayoutPreset]) {
        guard deadline == nil, let selected = protectedPreset else { return }
        if let updated = presets.first(where: { $0.id == selected.id }) {
            protectedPreset = updated
        } else {
            disableProtection()
        }
    }

    func refresh(discard: Bool = false) {
        guard deadline == nil else { return }
        do {
            let live = try backend.read()
            guard discard || live != original else { return }
            original = live
            draft = live
            message = live.screens.isEmpty || live.isValid ? nil : LayoutFailure.invalid.localizedDescription
        } catch {
            message = error.localizedDescription
        }
    }

    func preview(seconds: Int = 15) {
        guard deadline == nil, modified else { return }
        if !automatic && protectedPreset != nil { disableProtection() }
        do {
            guard try backend.read() == original else { throw LayoutFailure.changed }
            deadline = Date().addingTimeInterval(TimeInterval(seconds))
            try backend.write(draft, .forAppOnly)
            message = nil
            timeout = Task {
                do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
                if !Task.isCancelled { finish(keep: false) }
            }
        } catch {
            deadline = nil
            message = error.localizedDescription
        }
    }

    func finish(keep: Bool) {
        guard deadline != nil else { return }
        if automatic && !keep { select(nil) }
        do {
            let live = try backend.read()
            // 热插拔会复用显示器编号。身份变化时不能再写旧布局。
            let sameDevices = live.screens.elementsEqual(original.screens) { $0.id == $1.id && $0.uuid == $1.uuid }
            guard sameDevices else {
                if automatic { select(nil) }
                endPreview()
                throw LayoutFailure.changed
            }
            if automatic && keep && protectedPreset?.restoring(on: live) != live {
                message = "系统未采用完整布局，无法保留。"
                return
            }
            try backend.write(keep ? draft : original, keep ? .forSession : .forAppOnly)
            if automatic && keep { select(protectedPreset) }
            endPreview()
        } catch {
            message = error.localizedDescription
            if !keep && deadline != nil { message = "恢复失败。请退出应用以结束试用。\n" + error.localizedDescription }
        }
    }

    private func endPreview() {
        protection?.dismiss()
        automatic = false
        timeout?.cancel()
        timeout = nil
        deadline = nil
        refresh(discard: true)
    }
}

// ---- 保护只在用户选定布局后生效，不轮询显示器 ----
extension LayoutSession {
    func startProtection(otherTrial: @escaping () -> Bool) {
        guard protection == nil else { return }
        self.otherTrial = otherTrial
        let watcher = LayoutProtection()
        protection = watcher
        watcher.observe(session: self)
        if NSEvent.modifierFlags.contains(.option) {
            disableProtection()
            return
        }
        guard let id = defaults?.string(forKey: LayoutProtection.selectionKey),
              let data = defaults?.data(forKey: LayoutPreset.storageKey),
              let saved = LayoutPreset.decode(data),
              let preset = saved.first(where: { $0.id.uuidString == id }) else { return }
        protect(preset)
    }

    func protect(_ preset: LayoutPreset) {
        guard deadline == nil else { return }
        select(preset)
        scheduleProtection()
    }

    func disableProtection() {
        if automatic { finish(keep: false) } else { select(nil) }
    }

    private func select(_ preset: LayoutPreset?) {
        pendingCheck?.cancel()
        pendingCheck = nil
        protectedPreset = preset
        defaults?.set(preset?.id.uuidString, forKey: LayoutProtection.selectionKey)
    }

    func scheduleProtection(after delay: Duration = .seconds(1)) {
        guard protectedPreset != nil, deadline == nil else { return }
        pendingCheck?.cancel()
        pendingCheck = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            if !Task.isCancelled { self?.restoreIfNeeded() }
        }
    }

    func restoreIfNeeded(seconds: Int = 15) {
        guard let preset = protectedPreset, deadline == nil, !modified, !otherTrial() else { return }
        guard let live = try? backend.read(), live.isValid,
              let target = preset.restoring(on: live), target != live else { return }
        original = live
        draft = target
        // 先清除启动时的选择。试用中退出或崩溃后，下次启动保持停用。
        defaults?.removeObject(forKey: LayoutProtection.selectionKey)
        automatic = true
        preview(seconds: seconds)
        guard deadline != nil else {
            automatic = false
            select(nil)
            draft = original
            return
        }
        protection?.present(session: self, preset: preset)
    }
}
