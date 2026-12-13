/**
 * [INPUT]: 图片上的点按与拖动、原图尺寸、文字和 PixelColor。Core Text 排版，PinnedImage 与 ImageExport 核验单帧。
 * [OUTPUT]: AnnotationMark 在原图坐标绘制形状和标签。AnnotationHistory 按可见序号推导下一项。AnnotationFile 按需合成 PNG。
 * [POS]: 截图标注的绘图和文件边界。预览与导出复用同一条绘图路径，导出仅在原尺寸位图上合成一次。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation
import CoreGraphics
import CoreText

struct AnnotationMark: Equatable, Sendable {
    enum Tool: String, CaseIterable, Sendable {
        case arrow = "箭头", box = "方框", cover = "实心遮盖", text = "文字", step = "序号"

        var isLabel: Bool { self == .text || self == .step }
    }

    enum LabelSize: String, CaseIterable, Sendable {
        case small = "小", regular = "中", large = "大"

        fileprivate var scale: CGFloat {
            switch self {
            case .small: 0.75
            case .regular: 1
            case .large: 1.5
            }
        }
    }

    private let tool: Tool
    private let color: PixelColor
    private let start, end: CGPoint
    private let title: String
    private let labelSize: LabelSize
    let pixels: CGSize
    fileprivate var isStep: Bool { tool == .step }

    static let maxCharacters = 80
    static func validCaption(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.prefix(maxCharacters + 1).count <= maxCharacters,
              trimmed.rangeOfCharacter(from: .newlines) == nil else { return nil }
        return trimmed
    }

    init?(_ tool: Tool, color: PixelColor, start: CGPoint, end: CGPoint, canvas: CGSize, pixels: CGSize,
          caption: String = "", step: Int = 1, labelSize: LabelSize = .regular) {
        guard canvas.width > 0, canvas.height > 0, pixels.width > 0, pixels.height > 0,
              canvas.width.isFinite, canvas.height.isFinite, pixels.width.isFinite, pixels.height.isFinite,
              (0...canvas.width).contains(start.x), (0...canvas.height).contains(start.y),
              end.x.isFinite, end.y.isFinite else { return nil }
        func pixel(_ point: CGPoint) -> CGPoint {
            CGPoint(x: min(max(point.x, 0), canvas.width) / canvas.width * pixels.width,
                    y: min(max(point.y, 0), canvas.height) / canvas.height * pixels.height)
        }
        let a = pixel(start), b = pixel(end)
        switch tool {
        case .text:
            guard let text = Self.validCaption(caption) else { return nil }
            title = text
        case .step:
            guard step > 0 else { return nil }
            title = String(step)
        default:
            guard a != b, tool == .arrow || (a.x != b.x && a.y != b.y) else { return nil }
            title = ""
        }
        self.labelSize = labelSize
        self.tool = tool
        self.color = color
        self.pixels = pixels
        self.start = a
        self.end = b
    }

    // MARK: - 左上角为原点。遮盖向外取整到整像素，固定不透明度，避免边缘混入被遮盖内容。
    func draw(in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        let ink = CGColor(srgbRed: CGFloat(color.red) / 255, green: CGFloat(color.green) / 255,
                          blue: CGFloat(color.blue) / 255, alpha: 1)
        context.setFillColor(ink)
        context.setStrokeColor(ink)
        let line = max(2, min(pixels.width, pixels.height) / 160)
        context.setLineWidth(line)
        let dx = end.x - start.x, dy = end.y - start.y
        let box = CGRect(origin: start, size: CGSize(width: dx, height: dy)).standardized
        switch tool {
        case .text, .step:
            drawLabel(in: context)
        case .cover:
            context.fill(box.integral)
        case .box:
            context.stroke(box)
        case .arrow:
            let length = hypot(dx, dy)
            let head = min(line * 4, length * 0.6)
            context.translateBy(x: start.x, y: start.y)
            context.rotate(by: atan2(dy, dx))
            context.setLineCap(.round)
            context.setLineWidth(min(line, length / 4))
            context.move(to: .zero)
            context.addLine(to: CGPoint(x: length - head, y: 0))
            context.strokePath()
            context.move(to: CGPoint(x: length, y: 0))
            context.addLine(to: CGPoint(x: length - head, y: head * 0.48))
            context.addLine(to: CGPoint(x: length - head, y: -head * 0.48))
            context.fillPath()
        }
    }

    // MARK: - 标签以松手处为中心。原图边缘先平移，整张图仍放不下才同比缩小。
    private func drawLabel(in context: CGContext) {
        let em = max(16, min(pixels.width, pixels.height) / 26) * labelSize.scale
        guard let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, em, nil) else { return }
        let luminance = color.relativeLuminance + 0.05
        let darkText = luminance / 0.05 >= 1.05 / luminance
        let text = NSAttributedString(string: title, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: darkText ? 0 : 1, alpha: 1)
        ])
        let line = CTLineCreateWithAttributedString(text)
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let glyphs = ink.isEmpty ? CTLineGetBoundsWithOptions(line, []) : ink
        let height = max(em * 1.65, glyphs.height + em * 0.55)
        let width = max(height, glyphs.width + em * 0.9)
        let scale = min(1, pixels.width / width, pixels.height / height)
        let x = min(max(end.x, width * scale / 2), pixels.width - width * scale / 2)
        let y = min(max(end.y, height * scale / 2), pixels.height - height * scale / 2)
        context.translateBy(x: x, y: y)
        // Core Text 使用向上为正的坐标。文字矩阵不随图形状态栈还原。
        context.scaleBy(x: scale, y: -scale)
        let frame = CGRect(x: -width / 2, y: -height / 2, width: width, height: height)
        let radius = isStep ? height / 2 : em * 0.3
        context.addPath(CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.fillPath()
        let matrix = context.textMatrix
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: -glyphs.midX, y: -glyphs.midY)
        CTLineDraw(line, context)
        context.textMatrix = matrix
    }
}

struct AnnotationHistory {
    private(set) var marks: [AnnotationMark] = []
    private var undone: [AnnotationMark] = []
    var canRedo: Bool { !undone.isEmpty }
    var nextStep: Int { marks.lazy.filter(\.isStep).count + 1 }

    mutating func append(_ mark: AnnotationMark) {
        marks.append(mark)
        undone.removeAll()
    }

    mutating func undo() {
        if let mark = marks.popLast() { undone.append(mark) }
    }

    mutating func redo() {
        if let mark = undone.popLast() { marks.append(mark) }
    }
}

// MARK: - 编辑器只持有小图。保存或复制时重新核实同一文件。交付 PNG 之前释放原图。
actor AnnotationFile: Identifiable {
    private let source: PinnedImage

    init(_ source: PinnedImage) { self.source = source }

    func preview() throws -> PinnedImage.Preview {
        try autoreleasepool { try PinnedImage.sizedPreview(source.readData(), singleFrame: true) }
    }

    func png(_ marks: [AnnotationMark]) throws -> Data {
        guard !marks.isEmpty else { throw ImageExportError.encode }
        let image = try autoreleasepool {
            try ImageExport().raster(source.readData()) { context in
                let pixels = CGSize(width: context.width, height: context.height)
                context.translateBy(x: 0, y: pixels.height)
                context.scaleBy(x: 1, y: -1)
                for mark in marks {
                    guard mark.pixels == pixels else { throw PinError.file }
                    try Task.checkCancellation()
                    mark.draw(in: context)
                }
            }
        }
        try Task.checkCancellation()
        guard let data = PinnedImage.png(image) else { throw ImageExportError.encode }
        return data
    }

    func save(_ marks: [AnnotationMark], to url: URL) throws {
        guard url.isFileURL, (url.host ?? "").isEmpty else { throw ImageExportError.folder }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let folder = url.deletingLastPathComponent()
        guard try folder.resourceValues(forKeys: [.volumeIsLocalKey]).volumeIsLocal == true else {
            throw ImageExportError.folder
        }
        let data = try png(marks)
        try Task.checkCancellation()
        try data.write(to: url, options: .withoutOverwriting)
    }
}
