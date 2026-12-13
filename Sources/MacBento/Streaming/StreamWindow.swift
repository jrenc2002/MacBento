/**
 * [INPUT]: 接收 ScreenCaptureKit 最新帧、StreamImage 设置、原屏身份、目标屏幕和会话提供的播放命令。
 * [OUTPUT]: StreamWindow 暂停时复制原图。整屏画中画接收 ⌘ 点按和右键定位，执行前复核指针落点。
 * [POS]: 暂停不占用共享采集队列的帧。最后一个视图释放时归还 Metal 队列与缓存。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import CoreImage
import MetalKit

struct StreamWindowOptions: Equatable {
    var opacity: CGFloat = 1
    var clickThrough = false
    var locked = false
    var titleBar = true
    var shadow = true
    var floating = true

    var ignoresMouse: Bool { clickThrough || opacity == 0 }
}

@MainActor
final class StreamWindow: NSWindow {
    override var canBecomeKey: Bool { true }

    private let video: StreamCanvas
    let isPictureInPicture: Bool
    var playbackMenuItem: (() -> NSMenuItem?)?
    var pointerSource: StreamPointerSource? {
        didSet { video.toolTip = isPictureInPicture && pointerSource != nil ? StreamPointer.hint : nil }
    }
    private var commandClick: PointerClick?

    var options = StreamWindowOptions() {
        didSet {
            guard options != oldValue else { return }
            if isPictureInPicture {
                if options.titleBar != oldValue.titleBar { setTitleBar(options.titleBar) }
                level = options.floating ? .floating : .normal
                isMovableByWindowBackground = !options.locked
                isMovable = !options.locked
                hasShadow = options.shadow
            }
            alphaValue = options.opacity
            ignoresMouseEvents = options.ignoresMouse
        }
    }
    var currentFrame: CIImage? { video.frameImage }

    func cropPreview() -> CGImage? {
        guard let image = currentFrame else { return nil }
        let scale = min(1, 1000 / max(image.extent.width, image.extent.height))
        let small = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        return video.renderer.context.createCGImage(small, from: small.extent.integral)
    }

    var style: StreamImage {
        get { video.style }
        set { video.style = newValue }
    }

    init?(target: NSScreen?, style: StreamImage) {
        guard let canvas = StreamCanvas(style: style) else { return nil }
        self.video = canvas
        isPictureInPicture = target == nil
        let frame = target?.frame ?? CGRect(x: 0, y: 0, width: 512, height: 288)
        let mask: StyleMask = target == nil ? [.titled, .closable, .resizable] : .borderless
        super.init(contentRect: frame, styleMask: mask, backing: .buffered, defer: false)
        contentView = canvas
        backgroundColor = .black
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        if let target {
            level = .mainMenu + 1
            setFrame(target.frame, display: true)
        } else {
            title = "画中画"
            level = .floating
            contentMinSize = NSSize(width: 160, height: 90)
            isMovableByWindowBackground = true
            center()
        }
    }

    private func setTitleBar(_ visible: Bool) {
        let previous = contentRect(forFrameRect: frame)
        let savedTitle = title
        styleMask = visible ? [.titled, .closable, .resizable] : [.borderless, .resizable]
        title = savedTitle
        setFrame(frameRect(forContentRect: previous), display: true)
    }

    func place(_ anchor: StreamAnchor, on destination: NSScreen? = nil) {
        guard isPictureInPicture, let available = (destination ?? screen ?? NSScreen.main)?.visibleFrame else {
            return
        }
        let size = CGSize(width: min(frame.width, available.width), height: min(frame.height, available.height))
        let origin = anchor.origin(of: size, in: available)
        setFrame(CGRect(origin: origin, size: size), display: true)
    }

    func restoreControls() {
        options = StreamWindowOptions()
        if isPictureInPicture, let available = (screen ?? NSScreen.main)?.visibleFrame,
           !available.contains(frame) {
            place(.center)
        }
        if isVisible { orderFront(nil) }
    }

    override func cancelOperation(_ sender: Any?) { close() }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { close() } else { super.keyDown(with: event) }
    }

    // MARK: - ⌘ 点按须在浮窗拖动之前截获。只在松开后定位，拖动不触发。

    private struct PointerClick {
        let location: CGPoint
        let windowFrame: CGRect
        let pointer: StreamPointer
    }

    private func pointerClick(at location: CGPoint) -> PointerClick? {
        guard isPictureInPicture, !options.ignoresMouse, !video.inLiveResize,
              let source = pointerSource, let image = currentFrame,
              video.renderedSize == video.drawableSize,
              let pointer = StreamPointer(source: source, at: video.convert(location, from: nil),
                                          view: video.bounds, flipped: video.isFlipped,
                                          drawable: video.renderedSize, frame: image, style: style) else { return nil }
        return PointerClick(location: location, windowFrame: frame, pointer: pointer)
    }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            commandClick = nil
            let keys = event.modifierFlags.intersection([.command, .shift, .option, .control])
            if keys == .command, let click = pointerClick(at: event.locationInWindow) {
                commandClick = click
                return
            }
        case .leftMouseDragged where commandClick != nil:
            commandClick = nil
            return
        case .leftMouseUp:
            if let click = commandClick {
                commandClick = nil
                movePointer(click)
                return
            }
        default: break
        }
        super.sendEvent(event)
    }

    private func movePointer(_ click: PointerClick) {
        guard isVisible, frame == click.windowFrame,
              click.pointer.move(ifCurrent: pointerClick(at: click.location)?.pointer,
                                 read: StreamPointerSource.current, warp: CGWarpMouseCursorPosition) else {
            NSSound.beep()
            return
        }
    }

    @objc private func locateFromMenu(_ sender: NSMenuItem) {
        if let click = sender.representedObject as? PointerClick { movePointer(click) }
    }

    override func rightMouseDown(with event: NSEvent) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        if isPictureInPicture, pointerSource != nil {
            let item = menu.addItem(withTitle: "将指针移到原屏此处", action: #selector(locateFromMenu), keyEquivalent: "")
            item.target = self
            item.image = NSImage(systemSymbolName: "cursorarrow", accessibilityDescription: nil)
            item.toolTip = StreamPointer.hint
            item.representedObject = pointerClick(at: event.locationInWindow)
            item.isEnabled = item.representedObject != nil
            menu.addItem(.separator())
        }
        if let item = playbackMenuItem?() { menu.addItem(item) }
        menu.addItem(withTitle: "停止串流", action: #selector(close), keyEquivalent: "").target = self
        NSMenu.popUpContextMenu(menu, with: event, for: video)
    }

    // CIImage 默认延迟读取视频缓冲。立即绘制副本，防止多个窗口暂停在不同帧时占满同源队列。
    func holdFrame() -> Bool {
        guard let frame = currentFrame else { return true }
        guard let copy = video.renderer.context.createCGImage(
            frame, from: frame.extent, format: .BGRA8, colorSpace: frame.colorSpace ?? video.renderer.colorSpace,
            deferred: false
        ) else { return false }
        displayFrame(CIImage(cgImage: copy))
        return true
    }

    func displayFrame(_ frame: CIImage?) {
        video.frameImage = frame
    }
}

@MainActor
private final class StreamRenderer {
    private static weak var shared: StreamRenderer?
    let device: MTLDevice
    let context: CIContext
    let commandQueue: MTLCommandQueue
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    static func acquire() -> StreamRenderer? {
        if let shared { return shared }
        let renderer = StreamRenderer()
        shared = renderer
        return renderer
    }

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            return nil
        }
        self.device = device
        commandQueue = queue
        context = CIContext(mtlCommandQueue: queue, options: [
            .cacheIntermediates: false,
            .workingColorSpace: colorSpace
        ])
    }
}

// MARK: - 只在帧、窗口或滤镜变化时请求绘制，静止桌面不持续渲染

@MainActor
private final class StreamCanvas: MTKView {
    let renderer: StreamRenderer
    private(set) var renderedSize = CGSize.zero
    var frameImage: CIImage? {
        didSet {
            if frameImage?.extent != oldValue?.extent { renderedSize = .zero }
            needsDisplay = true
        }
    }
    var style: StreamImage { didSet { renderedSize = .zero; needsDisplay = true } }

    init?(style: StreamImage) {
        guard let renderer = StreamRenderer.acquire() else { return nil }
        self.renderer = renderer
        self.style = style
        super.init(frame: .zero, device: renderer.device)
        isPaused = true
        enableSetNeedsDisplay = true
        framebufferOnly = false
        colorspace = renderer.colorSpace
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        guard let drawable = currentDrawable, let command = renderer.commandQueue.makeCommandBuffer() else { return }
        let bounds = CGRect(x: 0, y: 0, width: drawable.texture.width, height: drawable.texture.height)
        let image = frameImage.map { style.render($0, in: bounds) } ?? CIImage(color: .black).cropped(to: bounds)
        renderer.context.render(image, to: drawable.texture, commandBuffer: command,
                                bounds: bounds, colorSpace: renderer.colorSpace)
        command.present(drawable)
        command.commit()
        renderedSize = bounds.size
    }
}
