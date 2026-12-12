/**
 * [INPUT]: EDRProbe 核实屏幕身份和显示模式。AppKit 提供屏幕坐标，Metal 提供浮点颜色。
 * [OUTPUT]: EDRSurface 在目标屏角提交单帧扩展动态范围内容。close 释放资源。
 * [POS]: Color 的检测亮点。只绘制自己的像素，系统余量由 EDRProbe 读取。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import Metal
import QuartzCore

@MainActor
final class EDRSurface {
    private enum Issue: LocalizedError {
        case invalidScreen, unavailable, drawFailed

        var errorDescription: String? {
            switch self {
            case .invalidScreen: return "此屏幕当前无法显示扩展动态范围内容。"
            case .unavailable: return "无法创建扩展动态范围绘图层。"
            case .drawFailed: return "无法提交扩展动态范围画面。"
            }
        }
    }

    private var output: Output?

    init(screen: NSScreen) throws {
        let peak = screen.maximumPotentialExtendedDynamicRangeColorComponentValue
        guard peak.isFinite, peak > 1,
              let frame = Self.patchFrame(in: screen.frame, scale: screen.backingScaleFactor) else {
            throw Issue.invalidScreen
        }
        let output = try Output(frame: frame, scale: screen.backingScaleFactor)
        do {
            try output.draw(white: min(2, Double(peak)))
            self.output = output
        } catch {
            output.close()
            throw error
        }
    }

    func close() {
        output?.close()
        output = nil
    }

    deinit {
        if let output { Task { @MainActor in output.close() } }
    }

    // --- 以屏幕左下角为原点，避开圆角。两边各占两个物理像素。 ---
    nonisolated static func patchFrame(in bounds: CGRect, scale: CGFloat) -> CGRect? {
        guard !bounds.isInfinite, scale.isFinite, scale > 0,
              bounds.origin.x.isFinite, bounds.origin.y.isFinite,
              bounds.size.width.isFinite, bounds.size.height.isFinite else { return nil }
        let edge = 2 / scale
        guard edge.isFinite, edge > 0, bounds.size.width >= edge, bounds.size.height >= edge else {
            return nil
        }
        let inset = min(24, (min(bounds.width, bounds.height) - edge) / 2)
        let offset = floor(inset * scale) / scale
        return CGRect(x: bounds.minX + offset, y: bounds.minY + offset, width: edge, height: edge)
    }

    // --- 检测期间仅保留浮窗和单帧画面。 ---
    @MainActor
    private final class Output {
        private let panel: NSPanel
        private let layer = CAMetalLayer()
        init(frame: CGRect, scale: CGFloat) throws {
            guard let device = MTLCreateSystemDefaultDevice(),
                  let space = CGColorSpace(name: CGColorSpace.extendedLinearSRGB) else {
                throw Issue.unavailable
            }
            panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.level = .floating
            panel.collectionBehavior = [.stationary, .ignoresCycle, .fullScreenAuxiliary]
            panel.hidesOnDeactivate = true
            panel.ignoresMouseEvents = true
            panel.isExcludedFromWindowsMenu = true
            panel.hasShadow = false
            panel.animationBehavior = .none
            panel.backgroundColor = .black
            layer.device = device
            layer.pixelFormat = .rgba16Float
            layer.colorspace = space
            layer.wantsExtendedDynamicRangeContent = true
            let view = NSView(frame: CGRect(origin: .zero, size: frame.size))
            view.layer = layer
            view.wantsLayer = true
            panel.contentView = view
            if panel.frame != frame { panel.setFrame(frame, display: false) }
            layer.contentsScale = scale
            layer.drawableSize = CGSize(width: 2, height: 2)
        }

        func draw(white: Double) throws {
            panel.orderFront(nil)
            guard let queue = layer.device?.makeCommandQueue(), let buffer = queue.makeCommandBuffer(),
                  let drawable = layer.nextDrawable() else {
                throw Issue.drawFailed
            }
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = drawable.texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            pass.colorAttachments[0].clearColor = MTLClearColorMake(white, white, white, 1)
            guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { throw Issue.drawFailed }
            encoder.endEncoding()
            buffer.present(drawable)
            buffer.commit()
        }

        func close() {
            panel.orderOut(nil)
            panel.contentView?.layer = nil
            panel.contentView = nil
            layer.device = nil
            panel.close()
        }
    }
}
