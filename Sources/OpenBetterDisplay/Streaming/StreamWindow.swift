/**
 * [INPUT]: 接收 ScreenCaptureKit 最新帧、StreamImage 设置与目标屏幕
 * [OUTPUT]: StreamWindow 在浮窗或指定屏幕显示实时画面
 * [POS]: AppKit 窗口只负责展示和退出，采集由 StreamSession 统一启停
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import CoreImage
import MetalKit

@MainActor
final class StreamWindow: NSWindow {
    override var canBecomeKey: Bool { true }

    private let video: StreamCanvas

    var style: StreamImage {
        get { video.style }
        set { video.style = newValue }
    }

    init?(target: NSScreen?, style: StreamImage) {
        guard let canvas = StreamCanvas(style: style) else { return nil }
        self.video = canvas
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

    override func cancelOperation(_ sender: Any?) { close() }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { close() } else { super.keyDown(with: event) }
    }

    override func rightMouseDown(with event: NSEvent) {
        let menu = NSMenu()
        menu.addItem(withTitle: "停止串流", action: #selector(close), keyEquivalent: "").target = self
        NSMenu.popUpContextMenu(menu, with: event, for: video)
    }

    func displayFrame(_ frame: CIImage?) {
        video.frameImage = frame
    }
}

// MARK: - 只在帧、窗口或滤镜变化时请求绘制，静止桌面不持续渲染

@MainActor
private final class StreamCanvas: MTKView {
    let context: CIContext
    let commandQueue: MTLCommandQueue
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    var frameImage: CIImage? { didSet { needsDisplay = true } }
    var style: StreamImage { didSet { needsDisplay = true } }

    init?(style: StreamImage) {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            return nil
        }
        self.style = style
        commandQueue = queue
        context = CIContext(mtlCommandQueue: queue, options: [
            .cacheIntermediates: false,
            .workingColorSpace: colorSpace
        ])
        super.init(frame: .zero, device: device)
        isPaused = true
        enableSetNeedsDisplay = true
        framebufferOnly = false
        colorspace = colorSpace
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        guard let drawable = currentDrawable, let command = commandQueue.makeCommandBuffer() else { return }
        let bounds = CGRect(x: 0, y: 0, width: drawable.texture.width, height: drawable.texture.height)
        let image = frameImage.map { style.render($0, in: bounds) } ?? CIImage(color: .black).cropped(to: bounds)
        context.render(image, to: drawable.texture, commandBuffer: command, bounds: bounds, colorSpace: colorSpace)
        command.present(drawable)
        command.commit()
    }
}
