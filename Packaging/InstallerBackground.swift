/**
 * [INPUT]: AppKit 离屏绘图与 dmg.py 提供的临时目录。安装窗内容区为 640 × 320 点。
 * [OUTPUT]: 为普通和高分辨率屏幕绘制同一份双语拖放指引。
 * [POS]: 仅生成访达背景。应用和“应用程序”图标由访达提供，可直接拖放。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit

func drawGuide() {
    let ink = NSColor(srgbRed: 0.09, green: 0.16, blue: 0.27, alpha: 1)
    let blue = NSColor(srgbRed: 0.12, green: 0.41, blue: 0.9, alpha: 1)
    let sky = NSColor(srgbRed: 0.89, green: 0.94, blue: 1, alpha: 1)
    NSGradient(starting: sky, ending: .white)!.draw(in: NSRect(x: 0, y: 0, width: 640, height: 320), angle: 90)

    func label(_ text: String, y: CGFloat, size: CGFloat, weight: NSFont.Weight, color: NSColor) {
        let title = NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color
        ])
        title.draw(at: NSPoint(x: round(320 - title.size().width / 2), y: y))
    }
    label("MacBento", y: 258, size: 28, weight: .bold, color: ink)
    label("将 MacBento 拖入“应用程序”", y: 46, size: 17, weight: .medium, color: ink)
    label("Drag MacBento to Applications", y: 24, size: 14, weight: .regular, color: ink.withAlphaComponent(0.75))

    // --- 箭头居中对齐两个可拖放图标 ---
    let arrow = NSBezierPath()
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    arrow.lineWidth = 6
    arrow.move(to: NSPoint(x: 289, y: 172))
    arrow.line(to: NSPoint(x: 351, y: 172))
    arrow.move(to: NSPoint(x: 333, y: 190))
    arrow.line(to: NSPoint(x: 351, y: 172))
    arrow.line(to: NSPoint(x: 333, y: 154))
    blue.setStroke()
    arrow.stroke()
}

let directory = URL(fileURLWithPath: CommandLine.arguments[1])
for scale in [1, 2] {
    let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 640 * scale, pixelsHigh: 320 * scale,
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    let transform = NSAffineTransform()
    transform.scale(by: CGFloat(scale))
    transform.concat()
    drawGuide()
    NSGraphicsContext.restoreGraphicsState()
    let name = scale == 1 ? "install.png" : "install@2x.png"
    try image.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name))
}
