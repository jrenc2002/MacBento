/**
 * [INPUT]: AppKit 提供前台应用和可用区域。WindowAccess 只在操作时读写窗口。WindowStep 计算同屏微调。WindowPair 协调两窗。WindowSnapSession 交付已核实的窗口、落点和布局名。
 * [OUTPUT]: WindowTiler 为面板和菜单提供单窗与双窗分屏。单窗微调与布局共用原位复核和还原。WindowHistory 保存连续分屏前的位置及双窗关系。
 * [POS]: 分屏的应用边界。后台只记住最近两个不同的前台应用，不读取标题或轮询窗口。拖动监听独立按需启动。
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
        let pairID: UUID?
    }
    private var entries: [Entry] = []
    let matches: (Handle, Handle) -> Bool

    init(matches: @escaping (Handle, Handle) -> Bool) { self.matches = matches }

    func original(_ handle: Handle) -> CGRect? {
        entries.first { matches($0.handle, handle) }?.original
    }

    mutating func remove(_ handle: Handle) {
        entries.removeAll { matches($0.handle, handle) }
    }

    mutating func record(_ handle: Handle, from start: CGRect, to result: CGRect) {
        guard start != result else { return }
        save([entry(handle, from: start, to: result, pairID: nil)])
    }

    // 两窗共用一次记录编号，换序后仍能还原。先取出两个起点，再执行容量淘汰。
    mutating func recordPair(_ first: Handle, _ second: Handle, from start: WindowPairFrames, to result: WindowPairFrames) {
        guard start != result else { return }
        let id = UUID()
        save([entry(first, from: start.first, to: result.first, pairID: id),
              entry(second, from: start.second, to: result.second, pairID: id)])
    }

    func pairOriginals(_ first: Handle, _ second: Handle, at current: WindowPairFrames) -> WindowPairFrames? {
        guard let a = entries.first(where: { matches($0.handle, first) }),
              let b = entries.first(where: { matches($0.handle, second) }),
              a.pairID != nil, a.pairID == b.pairID, a.placed == current.first, b.placed == current.second
        else { return nil }
        return WindowPairFrames(first: a.original, second: b.original)
    }

    private func entry(_ handle: Handle, from start: CGRect, to result: CGRect, pairID: UUID?) -> Entry {
        let previous = entries.first { matches($0.handle, handle) && $0.placed == start }
        return Entry(handle: handle, original: previous?.original ?? start, placed: result, pairID: pairID)
    }

    private mutating func save(_ updates: [Entry]) {
        for item in updates { remove(item.handle) }
        entries.append(contentsOf: updates)
        if entries.count > 20 { entries.removeFirst(entries.count - 20) }
    }
}

struct WindowAppPair: Equatable {
    let first: NSRunningApplication
    let second: NSRunningApplication

    var names: (first: String, second: String) {
        let a = first.localizedName ?? "应用"
        let b = second.localizedName ?? "应用"
        guard a == b else { return (a, b) }
        return ("\(a) (\(first.processIdentifier))", "\(b) (\(second.processIdentifier))")
    }
}

@MainActor
final class WindowTiler: ObservableObject {
    static let shared = WindowTiler()
    static let gapKey = "WindowTilingGap"
    @Published private(set) var target: NSRunningApplication?
    private var previous: NSRunningApplication?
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
        previous = target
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

    func apply(_ step: WindowStep, distance: WindowStep.Distance) {
        apply(title: step.title) { window, screens, gap in
            step.target(for: window, screens: screens, gap: gap, distance: distance)
        }
    }

    func apply(_ preset: WindowPreset, feedback: Bool = false) {
        apply(title: preset.name, feedback: feedback, layout: preset.grid.target)
    }

    var appPair: WindowAppPair? {
        guard let target, let previous, !target.isTerminated, !previous.isTerminated,
              !target.isHidden, !previous.isHidden else { return nil }
        return WindowAppPair(first: target, second: previous)
    }

    func applyPair(_ action: WindowPairAction, expected: WindowAppPair?, feedback: Bool = false) {
        remember(NSWorkspace.shared.frontmostApplication)
        guard let expected, let current = appPair else {
            return report(WindowPairAction.hint, error: true, feedback: feedback)
        }
        do {
            guard current == expected else { throw WindowPairError.changed }
            let first = try WindowAccess.focused(pid: current.first.processIdentifier)
            let second = try WindowAccess.focused(pid: current.second.processIdentifier)
            let areas = Self.areas
            let pair = WindowPair(first: first, second: second, placement: { $0.placement }) {
                guard self.appPair == expected, Self.areas == areas else { return false }
                let a = try WindowAccess.focused(pid: current.first.processIdentifier)
                let b = try WindowAccess.focused(pid: current.second.processIdentifier)
                return first.isSameWindow(as: a) && second.isSameWindow(as: b)
            }
            let gap = CGFloat(UserDefaults.standard.integer(forKey: Self.gapKey))
            try pair.apply(action, screens: areas, gap: gap, history: &history)
            report("\(current.names.first) · \(current.names.second) · \(action.title)", error: false, feedback: feedback)
        } catch { report(error.localizedDescription, error: true, feedback: feedback) }
    }

    // 只使用被拖动的窗口。拖动后焦点丢失时不回退到应用主窗口。
    func applySnap(_ destination: WindowSnap.Target, to window: WindowAccess, original: CGRect, dropped: CGRect) {
        do {
            let commit = try window.placement.prepare(destination.rect, from: dropped)
            let actual = try commit()
            history.record(window, from: original, to: actual)
            report(destination.title, error: false, feedback: false)
        } catch { report(error.localizedDescription, error: true, feedback: true) }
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
                let commit = try window.placement.prepare(desired, from: current)
                let actual = try commit()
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
