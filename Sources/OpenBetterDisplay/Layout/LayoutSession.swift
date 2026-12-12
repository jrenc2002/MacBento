/**
 * [INPUT]: 依赖 CoreGraphics 配置事务、ColorSync 设备 UUID 和 NSScreen 名称。
 * [OUTPUT]: LayoutSession 读取在线屏，先试用布局，再确认或撤销。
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
    static let shared = LayoutSession(backend: .system)
    @Published var draft = LayoutDraft(screens: [], main: 0)
    @Published private(set) var deadline: Date?
    @Published var message: String?
    private var original = LayoutDraft(screens: [], main: 0)
    private var timeout: Task<Void, Never>?
    private let backend: LayoutBackend

    init(backend: LayoutBackend) {
        self.backend = backend
    }

    var modified: Bool { draft != original }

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
        do {
            guard try backend.read() == original else { throw LayoutFailure.changed }
            try backend.write(draft, .forAppOnly)
            message = nil
            deadline = Date().addingTimeInterval(TimeInterval(seconds))
            timeout = Task {
                do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
                if !Task.isCancelled { finish(keep: false) }
            }
        } catch {
            message = error.localizedDescription
        }
    }

    func finish(keep: Bool) {
        guard deadline != nil else { return }
        do {
            let live = try backend.read()
            // 热插拔会复用显示器编号。身份变化时不能再写旧布局。
            let sameDevices = live.screens.elementsEqual(original.screens) { $0.id == $1.id && $0.uuid == $1.uuid }
            guard sameDevices else {
                endPreview()
                throw LayoutFailure.changed
            }
            try backend.write(keep ? draft : original, keep ? .forSession : .forAppOnly)
            endPreview()
        } catch {
            message = error.localizedDescription
            if !keep && deadline != nil { message = "恢复失败。请退出应用以结束试用。\n" + error.localizedDescription }
        }
    }

    private func endPreview() {
        timeout?.cancel()
        timeout = nil
        deadline = nil
        refresh(discard: true)
    }
}
