/**
 * [INPUT]: AppKit 的矢量路径和渐变，命令行指定输出目录。
 * [OUTPUT]: 用三格滑块、亮度和声音图形生成 MacBento 图标集，供 iconutil 转换。
 * [POS]: 打包时绘制图标，应用启动不创建绘图上下文。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit

func drawBento(size: Int) {
    func shape(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
    }
    func color(_ hex: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
    func gradient(_ path: NSBezierPath, _ bottom: Int, _ top: Int, angle: CGFloat = 72) {
        NSGradient(starting: color(bottom), ending: color(top))?.draw(in: path, angle: angle)
    }
    func shadow(_ depth: CGFloat, _ blur: CGFloat) {
        let shadow = NSShadow()
        shadow.shadowOffset = NSSize(width: 0, height: -depth)
        shadow.shadowBlurRadius = blur
        shadow.shadowColor = color(0x08183F).withAlphaComponent(0.28)
        shadow.set()
    }
    // MARK: - 统一圆角外框。三个分格对应滑块、亮度和声音。
    let base = shape(100, 100, 824, 824, 188)
    NSGraphicsContext.saveGraphicsState()
    shadow(12, 26)
    color(0xA5B4CC).setFill()
    base.fill()
    NSGraphicsContext.restoreGraphicsState()
    gradient(shape(100, 106, 824, 818, 188), 0xCBD7EC, 0xFFFFFF)
    gradient(shape(111, 123, 802, 791, 178), 0xEAF0FF, 0xFFFFFF)
    let blue = shape(169, 177, 326, 679, 115)
    let orange = shape(529, 535, 326, 321, 106)
    let purple = shape(529, 177, 326, 324, 106)
    gradient(blue, 0x104CDB, 0x35CAFF)
    gradient(orange, 0xFC642A, 0xFFBD30)
    gradient(purple, 0x5534D5, 0xA679FF)
    for panel in [blue, orange, purple] {
        NSColor.black.withAlphaComponent(0.08).setStroke()
        panel.lineWidth = 5
        panel.stroke()
    }
    guard size >= 32 else { return }
    NSColor.white.withAlphaComponent(0.54).setFill()
    shape(311, 271, 42, 490, 21).fill()
    NSGraphicsContext.saveGraphicsState()
    shadow(10, 18)
    NSColor.white.setFill()
    shape(310, 271, 44, 300, 22).fill()
    gradient(shape(240, 486, 184, 184, 92), 0xCFE8FF, 0xFFFFFF)
    NSGraphicsContext.restoreGraphicsState()
    NSColor.white.setFill()
    shape(639, 642, 106, 106, 53).fill()
    for index in 0..<8 {
        let angle = CGFloat(index) * .pi / 4
        let ray = NSBezierPath()
        ray.lineWidth = 21
        ray.lineCapStyle = .round
        ray.move(to: NSPoint(x: 692 + cos(angle) * 85, y: 695 + sin(angle) * 85))
        ray.line(to: NSPoint(x: 692 + cos(angle) * 103, y: 695 + sin(angle) * 103))
        NSColor.white.setStroke()
        ray.stroke()
    }
    for (index, height) in [64, 139, 205, 114, 60].enumerated() {
        shape(CGFloat(581 + index * 48), 339 - CGFloat(height) / 2, 30, CGFloat(height), 15).fill()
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
        drawBento(size: size)
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(side)x\(side)" + (scale == 2 ? "@2x" : "") + ".png"
        let directory = URL(fileURLWithPath: CommandLine.arguments[1])
        try image.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name))
    }
}
