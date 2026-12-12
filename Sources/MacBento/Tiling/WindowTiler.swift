/**
 * [INPUT]: AppKit 提供前台应用和可用区域。WindowPreset 提供相对选区。WindowAccess 仅在用户操作时读写窗口。
 * [OUTPUT]: WindowTiler 为预设和自选网格共用一条窗口写入路径。WindowHistory 保留连续分屏前的位置。
 * [POS]: 分屏的应用边界。后台只记住最近的前台应用，不读取标题、监控鼠标或轮询窗口。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import Combine

// MARK: - 连续分屏只记初始位置。用户手动搬动窗口后，舍弃旧起点。
@MainActor
struct WindowHistory<Handle> {
    private struct Entry {
        let handle: Handle
        let original: CGRect
        let placed: CGRect
    }
    private var entries: [Entry] = []
    private let matches: (Handle, Handle) -> Bool

    init(matches: @escaping (Handle, Handle) -> Bool) { self.matches = matches }

    func original(_ handle: Handle) -> CGRect? {
        entries.first { matches($0.handle, handle) }?.original
    }

    mutating func remove(_ handle: Handle) {
        entries.removeAll { matches($0.handle, handle) }
    }

    mutating func record(_ handle: Handle, from start: CGRect, to result: CGRect) {
        guard start != result else { return }
        let previous = entries.first { matches($0.handle, handle) && $0.placed == start }
        remove(handle)
        if entries.count >= 20 { entries.removeFirst() }
        entries.append(Entry(handle: handle, original: previous?.original ?? start, placed: result))
    }
}

@MainActor
final class WindowTiler: ObservableObject {
    static let shared = WindowTiler()
    static let gapKey = "WindowTilingGap"
    @Published private(set) var target: NSRunningApplication?
    @Published private(set) var message: String?
    @Published private(set) var failed = false
    private var activation: AnyCancellable?
    private var history = WindowHistory<WindowAccess> { $0.isSameWindow(as: $1) }

    func start() {
        guard activation == nil else { return }
        remember(NSWorkspace.shared.frontmostApplication)
        activation = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .sink { [weak self] event in
                self?.remember(event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
            }
    }

    private func remember(_ app: NSRunningApplication?) {
        guard let app, app.processIdentifier != getpid(), app.activationPolicy == .regular,
              !app.isTerminated, target != app else { return }
        target = app
        message = nil
    }

    static var areas: [CGRect] {
        let screens = NSScreen.screens
        guard let top = screens.first?.frame.maxY else { return [] }
        return screens.map { WindowTile.topDown($0.visibleFrame, primaryTop: top) }
            .filter(WindowTile.isUsable)
            .sorted { $0.minX == $1.minX ? $0.minY < $1.minY : $0.minX < $1.minX }
    }

    func apply(_ tile: WindowTile, feedback: Bool = false) {
        apply(title: tile.title, restore: tile == .tileRestore, crossesScreens: tile.crossesScreens,
              feedback: feedback, layout: tile.target)
    }

    func apply(_ selection: WindowGrid) {
        apply(title: "网格分屏", layout: selection.target)
    }

    func apply(_ preset: WindowPreset, feedback: Bool = false) {
        apply(title: preset.name, feedback: feedback, layout: preset.grid.target)
    }

    private func apply(title: String, restore: Bool = false, crossesScreens: Bool = false,
                       feedback: Bool = false, layout: (CGRect, [CGRect], CGFloat) -> CGRect?) {
        remember(NSWorkspace.shared.frontmostApplication)
        do {
            guard let target, !target.isTerminated else {
                return report("请先切到要分屏的应用。", error: true, feedback: feedback)
            }
            let window = try WindowAccess.focused(pid: target.processIdentifier)
            let areas = Self.areas
            if restore {
                guard let original = history.original(window) else {
                    return report("这个窗口没有分屏记录。", error: true, feedback: feedback)
                }
                guard WindowTile.containing(original, in: areas) != nil else {
                    return report("原屏幕已断开，请重新选择位置。", error: true, feedback: feedback)
                }
                _ = try window.place(original)
                history.remove(window)
            } else {
                let current = try window.frame()
                let gap = CGFloat(UserDefaults.standard.integer(forKey: Self.gapKey))
                guard let desired = layout(current, areas, gap) else {
                    let reason = crossesScreens && areas.count < 2 ? "需要第二块屏幕。" : "找不到可用的分屏区域。"
                    return report(reason, error: true, feedback: feedback)
                }
                let actual = try window.place(desired)
                history.record(window, from: current, to: actual)
            }
            report((target.localizedName ?? "窗口") + " · " + title, error: false, feedback: feedback)
        } catch { report(error.localizedDescription, error: true, feedback: feedback) }
    }

    private func report(_ text: String, error: Bool, feedback: Bool) {
        failed = error
        message = text
        if feedback {
            ShortcutController.shared.showFeedback(symbol: error ? "exclamationmark.triangle" : "rectangle.split.2x1",
                                                      title: text, value: nil)
        }
    }
}
