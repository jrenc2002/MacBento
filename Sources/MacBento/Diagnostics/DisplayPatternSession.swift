/**
 * [INPUT]: 工作区给出选中屏幕。ModeRecovery 复核身份、模式、活动和镜像状态。AppKit 提供当前桌面与退出通知。
 * [OUTPUT]: DisplayPatternSession 仅在明确请求后创建一扇无边框检测窗。失焦、切换空间、变更屏幕或离页时销毁。
 * [POS]: Diagnostics 独立于模式试用。窗口只负责绘图和接收本地操作，退出时释放观察者和绘图视图。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import Combine

@MainActor
final class DisplayPatternSession: ObservableObject {
    typealias Presenter = (DisplayInfo, DisplayPattern, @escaping () -> Void) -> (() -> Void)?

    @Published private(set) var warning: String?
    private let present: Presenter
    private let center: NotificationCenter
    private let spaces: NotificationCenter
    private var observers = Set<AnyCancellable>()
    private var dismiss: (() -> Void)?

    convenience init() {
        self.init(center: .default, spaces: NSWorkspace.shared.notificationCenter, present: Self.window)
    }

    init(center: NotificationCenter, spaces: NotificationCenter? = nil, present: @escaping Presenter) {
        self.center = center
        self.spaces = spaces ?? center
        self.present = present
    }

    func show(_ pattern: DisplayPattern, on display: DisplayInfo) {
        hide()
        guard let close = present(display, pattern, { [weak self] in self?.hide() }) else {
            warning = "请先结束显示试用，确认屏幕已唤醒、未镜像，再刷新显示器。"
            return
        }
        dismiss = close
        for (source, name) in [(center, NSApplication.willResignActiveNotification),
                               (center, NSApplication.didChangeScreenParametersNotification),
                               (spaces, NSWorkspace.activeSpaceDidChangeNotification),
                               (spaces, NSWorkspace.screensDidSleepNotification)] {
            source.publisher(for: name).sink { [weak self] _ in self?.hide() }.store(in: &observers)
        }
    }

    func hide() {
        observers.removeAll()
        let close = dismiss
        dismiss = nil
        close?()
        warning = nil
    }

    // MARK: - 同一编号若落在两个桌面上，不能按第一个结果选择窗口。
    static func accepts(_ display: DisplayInfo, among screens: [DisplayInfo],
                        verify: (DisplayInfo, [DisplayInfo]) -> Bool) -> Bool {
        guard !display.uuid.isEmpty, screens.filter({ $0.id == display.id }).map(\.uuid) == [display.uuid]
        else { return false }
        return verify(display, screens)
    }

    private static func window(_ display: DisplayInfo, _ pattern: DisplayPattern,
                               close: @escaping () -> Void) -> (() -> Void)? {
        guard NSApp.isActive, (NSApp.delegate as? DisplayDelegate)?.hasDisplayPreview != true,
              ColorController.current?.trialID == nil,
              accepts(display, among: DisplayCatalog.screens(includeModes: false), verify: ModeRecovery.canApply),
              let screen = AdvancedDisplayAPI.screen(display.id), !screen.frame.isEmpty else { return nil }

        let panel = PatternWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.hasShadow = false
        panel.isMovable = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
        panel.animationBehavior = .none
        panel.contentView = PatternView(pattern)
        panel.setFrame(screen.frame, display: false)
        panel.makeKeyAndOrderFront(nil)
        let dismiss = {
            panel.finish = nil
            panel.orderOut(nil)
            panel.contentView = nil
            panel.close()
        }
        guard panel.isKeyWindow, panel.screen == screen, panel.frame == screen.frame else {
            dismiss()
            return nil
        }
        panel.finish = close
        return dismiss
    }
}

// MARK: - 事件只在检测窗内生效。不注册系统按键，不隐藏指针。
private final class PatternWindow: NSPanel {
    var finish: (() -> Void)?
    override var canBecomeKey: Bool { true }

    override func resignKey() {
        super.resignKey()
        finish?()
    }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            finish?()
        case .keyDown:
            guard let canvas = contentView as? PatternView else { return }
            switch canvas.pattern.action(key: event.keyCode, repeating: event.isARepeat) {
            case .exit: finish?()
            case .show(let pattern): canvas.pattern = pattern
            case .none: super.sendEvent(event)
            }
        default: super.sendEvent(event)
        }
    }
}

private final class PatternView: NSView {
    var pattern: DisplayPattern { didSet { needsDisplay = true } }
    override var isOpaque: Bool { true }

    init(_ pattern: DisplayPattern) {
        self.pattern = pattern
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        pattern.draw(in: context, bounds: bounds, scale: window?.backingScaleFactor ?? 1)
    }
}
