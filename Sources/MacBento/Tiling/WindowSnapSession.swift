/**
 * [INPUT]: NSEvent 旁听外部鼠标与修饰键。WindowAccess 短时读取焦点。NSScreen 提供工作区。WindowPresetStore 提供八个区域的绑定。
 * [OUTPUT]: WindowSnapSession 仅启用时注册监听。松手和延迟写入前复核桌面、绑定、焦点和位置。
 * [POS]: 拖动分屏的事件边界。仅一次手势持有预设，移动不读取偏好。预览不接收输入，不修改系统平铺。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import Combine

@MainActor
final class WindowSnapSession: ObservableObject {
    static let key = "WindowSnapWithShift"
    private(set) static var current: WindowSnapSession?
    static var shared: WindowSnapSession {
        if let current { return current }
        let session = WindowSnapSession(defaults: .standard)
        current = session
        return session
    }

    static func resumeIfNeeded() {
        guard UserDefaults.standard.bool(forKey: key) else { return }
        shared.refresh()
    }

    private let defaults: UserDefaults
    @Published private(set) var enabled: Bool
    @Published private(set) var issue: String?
    private var monitor: Any?
    private var gesture: Any?
    private var observers = Set<AnyCancellable>()
    private var preview: NSPanel?
    private var shown: WindowSnap.Target?
    private var pending: Task<Void, Never>?

    init(defaults: UserDefaults) {
        self.defaults = defaults
        enabled = defaults.bool(forKey: Self.key)
    }

    func setEnabled(_ value: Bool) {
        defaults.set(value, forKey: Self.key)
        enabled = value
        refresh()
    }

    func refresh() {
        issue = nil
        guard enabled, WindowAccess.trusted else { shutdown(); return }
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            self?.begin(event)
        }
        if monitor == nil { issue = "无法监听拖动。请检查辅助功能权限后重新开启。" }
    }

    func shutdown() {
        cancel()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func cancel() {
        pending?.cancel()
        pending = nil
        if let gesture { NSEvent.removeMonitor(gesture) }
        gesture = nil
        observers.removeAll()
        hide()
    }

    static func accepts(_ flags: NSEvent.ModifierFlags) -> Bool {
        flags.intersection([.command, .option, .control, .shift]) == .shift
    }

    private static var gap: CGFloat { CGFloat(UserDefaults.standard.integer(forKey: WindowTiler.gapKey)) }
    private var bindings: WindowSnapBinding.Map? { try? WindowPresetStore(defaults: defaults).bindings() }

    private static func desktops() -> [WindowSnap.Desktop] {
        let screens = NSScreen.screens
        guard let top = screens.first?.frame.maxY else { return [] }
        return screens.compactMap { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32 else {
                return nil
            }
            return WindowSnap.Desktop(id: id, frame: WindowTile.topDown(screen.frame, primaryTop: top),
                                      visible: WindowTile.topDown(screen.visibleFrame, primaryTop: top))
        }
    }

    private struct Drag {
        let app: NSRunningApplication
        let window: WindowAccess
        let snap: WindowSnap

        @MainActor func focused() -> WindowAccess? {
            guard !app.isTerminated, !app.isHidden, app == NSWorkspace.shared.frontmostApplication,
                  let focused = try? WindowAccess.dragged(pid: app.processIdentifier),
                  window.isSameWindow(as: focused) else { return nil }
            return focused
        }
    }

    // MARK: - 未按住 Shift 时只收到按下事件，不查询任何外部窗口。
    private func begin(_ event: NSEvent) {
        if gesture != nil || pending != nil { cancel() }
        guard enabled, monitor != nil, event.clickCount == 1, Self.accepts(event.modifierFlags),
              let point = event.cgEvent?.location else { return }
        guard WindowAccess.trusted else { shutdown(); return }
        guard let app = NSWorkspace.shared.frontmostApplication, app.activationPolicy == .regular,
              app.processIdentifier != getpid(),
              let window = try? WindowAccess.dragged(pid: app.processIdentifier),
              let frame = try? window.frame(), let bindings,
              let snap = WindowSnap(window: frame, pointer: point, desktops: Self.desktops(),
                                    gap: Self.gap, bindings: bindings)
        else { return }
        let drag = Drag(app: app, window: window, snap: snap)
        gesture = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp, .flagsChanged]) {
            [weak self] event in self?.receive(event, drag: drag)
        }
        guard gesture != nil else { return }
        let center = NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification,
                      NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            watch(center, event)
        }
        watch(.default, NSApplication.didChangeScreenParametersNotification)
        // 仅本次手势持有截止任务。系统漏掉松手时也会释放窗口与预览。
        pending = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(20)) } catch { return }
            self?.cancel()
        }
    }

    private func watch(_ center: NotificationCenter, _ name: Notification.Name) {
        center.publisher(for: name).receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.cancel() }.store(in: &observers)
    }

    private func receive(_ event: NSEvent, drag: Drag) {
        guard gesture != nil, Self.accepts(event.modifierFlags) else { cancel(); return }
        guard event.type != .flagsChanged else { return }
        guard let point = event.cgEvent?.location else { cancel(); return }
        if event.type == .leftMouseUp {
            release(drag, at: point)
            return
        }
        // 只在进入候选区域时查询焦点，避免逐像素调用辅助功能。
        guard let target = drag.snap.target(at: point) else { hide(); return }
        guard shown != target else { return }
        hide()
        guard let window = drag.focused(), let frame = try? window.frame(), frame.size == drag.snap.original.size
        else { cancel(); return }
        guard drag.snap.followsPointer(frame, at: point) else { return }
        show(target)
    }

    private func release(_ drag: Drag, at point: CGPoint) {
        let previewed = shown
        cancel()
        guard let previewed, let focused = drag.focused(), let drop = try? focused.frame(), let bindings,
              let target = drag.snap.released(at: point, preview: previewed, frame: drop,
                                              desktops: Self.desktops(), gap: Self.gap, bindings: bindings) else { return }
        // 等应用完成原始拖动。若系统平铺或别的工具已移动窗口，不再覆盖。
        pending = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
            guard let self else { return }
            self.pending = nil
            guard self.enabled, NSEvent.pressedMouseButtons == 0,
                  drag.snap.desktops == Self.desktops(), drag.snap.gap == Self.gap, drag.snap.bindings == self.bindings,
                  let window = drag.focused(), (try? window.frame()) == drop else { return }
            WindowTiler.shared.applySnap(target, to: window, original: drag.snap.original, dropped: drop)
        }
    }

    // MARK: - 预览沿用辅助功能的目标矩形，只在绘制时翻转为 AppKit 坐标。
    private func show(_ target: WindowSnap.Target) {
        guard let top = NSScreen.screens.first?.frame.maxY else { return }
        let rect = WindowTile.topDown(target.rect, primaryTop: top)
        let panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        let view = NSView(frame: CGRect(origin: .zero, size: rect.size))
        view.wantsLayer = true
        view.layer?.cornerRadius = 14
        view.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.19).cgColor
        view.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.85).cgColor
        view.layer?.borderWidth = 3
        panel.contentView = view
        panel.orderFrontRegardless()
        preview = panel
        shown = target
    }

    private func hide() {
        preview?.orderOut(nil)
        preview = nil
        shown = nil
    }
}
