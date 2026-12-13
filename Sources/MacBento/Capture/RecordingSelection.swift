/**
 * [INPUT]: AppKit 提供屏幕位置和鼠标拖动事件。CapturePlan 裁剪选区并统一坐标。
 * [OUTPUT]: RecordingSelection 为录屏和单帧识别交付一个矩形。Esc、右键或桌面变化取消选择。
 * [POS]: 系统录屏命令不能同时使用交互截屏。该选框仅绘制透明遮罩，不读取桌面图像。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit

@MainActor
final class RecordingSelection: NSObject {
    private var panels: [NSPanel] = []
    private var continuation: CheckedContinuation<CGRect?, Never>?

    func choose(hint: String = "拖出录制区域 · 松开后开始 · Esc 取消") async -> CGRect? {
        let screens = NSScreen.screens
        guard let primaryTop = screens.first?.frame.maxY else { return nil }
        return await withCheckedContinuation { result in
            continuation = result
            NotificationCenter.default.addObserver(self, selector: #selector(cancel),
                name: NSApplication.didChangeScreenParametersNotification, object: nil)
            for screen in screens {
                let panel = RegionPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                                        backing: .buffered, defer: false)
                panel.isOpaque = false
                panel.backgroundColor = .clear
                panel.hasShadow = false
                panel.hidesOnDeactivate = false
                panel.isReleasedWhenClosed = false
                panel.level = .screenSaver
                panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
                panel.setFrame(screen.frame, display: false)
                let view = RegionView(frame: CGRect(origin: .zero, size: screen.frame.size))
                view.hint = hint
                view.primaryTop = primaryTop
                view.finish = { [weak self] in self?.finish($0) }
                panel.contentView = view
                panel.makeFirstResponder(view)
                panel.orderFrontRegardless()
                panels.append(panel)
            }
            panels.first?.makeKey()
        }
    }

    @objc func cancel() { finish(nil) }

    private func finish(_ area: CGRect?) {
        guard let result = continuation else { return }
        continuation = nil
        NotificationCenter.default.removeObserver(self)
        for panel in panels { panel.orderOut(nil) }
        panels.removeAll()
        result.resume(returning: area)
    }
}

private final class RegionPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private final class RegionView: NSView {
    var finish: ((CGRect?) -> Void)?
    var primaryTop: CGFloat = 0
    private var anchor: CGPoint?
    private var area: CGRect?
    var hint = ""

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
    override func cancelOperation(_ sender: Any?) { finish?(nil) }
    override func rightMouseDown(with event: NSEvent) { finish?(nil) }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { finish?(nil) }
        else { super.keyDown(with: event) }
    }

    override func mouseDown(with event: NSEvent) {
        anchor = convert(event.locationInWindow, from: nil)
        area = nil
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let anchor, let window else { return }
        let end = convert(event.locationInWindow, from: nil)
        area = CapturePlan.area(from: anchor, to: end, on: window.frame, primaryTop: primaryTop)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        mouseDragged(with: event)
        anchor = nil
        if let area { finish?(area) }
        else { hint = "选区至少需要 16 × 16 点 · Esc 取消"; needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.35).setFill()
        bounds.fill(using: .copy)
        var label = hint
        if let area, let window {
            let frame = area.offsetBy(dx: -window.frame.minX, dy: window.frame.maxY - primaryTop)
            NSColor.clear.setFill()
            frame.fill(using: .copy)
            NSColor.white.setStroke()
            NSBezierPath(rect: frame).stroke()
            label = "\(Int(area.width)) × \(Int(area.height)) 点 · Esc 取消"
        }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 14, weight: .medium), .foregroundColor: NSColor.white
        ]
        let size = label.size(withAttributes: attributes)
        let origin = CGPoint(x: (bounds.width - size.width) / 2, y: 58)
        NSColor.black.withAlphaComponent(0.78).setFill()
        NSBezierPath(roundedRect: CGRect(origin: origin, size: size).insetBy(dx: -16, dy: -9),
                     xRadius: 16, yRadius: 16).fill()
        label.draw(at: origin, withAttributes: attributes)
    }
}
