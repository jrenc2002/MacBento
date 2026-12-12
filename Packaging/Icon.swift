/**
 * [INPUT]: AppKit 的矢量路径和渐变，命令行指定输出目录。
 * [OUTPUT]: 生成 macOS 图标集，供 iconutil 转换。
 * [POS]: 打包时绘制图标，应用启动不创建绘图上下文。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit

func drawDisplay() {
    func shape(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
    }
    func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor {
        NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: 1)
    }
    let tile = shape(100, 100, 824, 824, 190)
    let shadow = NSShadow()
    shadow.shadowOffset = NSSize(width: 0, height: -12)
    shadow.shadowBlurRadius = 24
    shadow.shadowColor = .black.withAlphaComponent(0.24)
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    color(20, 30, 80).setFill()
    tile.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors: [color(12, 38, 119), color(28, 111, 231), color(86, 211, 255)])?.draw(in: tile, angle: 68)
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    NSColor.white.setFill()
    shape(192, 351, 640, 439, 62).fill()
    shape(452, 256, 120, 130, 17).fill()
    shape(342, 232, 340, 45, 22).fill()
    NSGraphicsContext.restoreGraphicsState()
    let panel = shape(229, 389, 566, 364, 31)
    NSGradient(colors: [color(88, 63, 221), color(31, 136, 252), color(40, 229, 204)])?.draw(in: panel, angle: 33)
    NSColor.white.setFill()
    NSBezierPath(ovalIn: NSRect(x: 445, y: 504, width: 134, height: 134)).fill()
    for i in 0..<8 {
        let angle = CGFloat(i) * .pi / 4
        let ray = NSBezierPath()
        ray.lineWidth = 23
        ray.lineCapStyle = .round
        ray.move(to: NSPoint(x: 512 + cos(angle) * 101, y: 571 + sin(angle) * 101))
        ray.line(to: NSPoint(x: 512 + cos(angle) * 132, y: 571 + sin(angle) * 132))
        NSColor.white.setStroke()
        ray.stroke()
    }
}

for side in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let size = side * scale
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
        let transform = NSAffineTransform()
        transform.scale(by: CGFloat(size) / 1024)
        transform.concat()
        drawDisplay()
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(side)x\(side)" + (scale == 2 ? "@2x" : "") + ".png"
        let directory = URL(fileURLWithPath: CommandLine.arguments[1])
        try image.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name))
    }
}
