/**
 * [INPUT]: 点按与拖动、当前裁剪范围、原图尺寸、文字和 PixelColor。Core Text 排版，PinnedImage 与 ImageExport 核验单帧。
 * [OUTPUT]: AnnotationMark 用原图坐标记录裁剪、形状和标签。AnnotationHistory 从末项恢复范围并绘制预览。AnnotationFile 只交付选区 PNG。
 * [POS]: 截图标注的绘图和文件边界。预览与导出共用笔画，合成后一次裁剪，避免逐步重采样。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation
import CoreGraphics
import CoreText

struct AnnotationMark: Equatable, Sendable {
    enum Tool: String, CaseIterable, Sendable {
        case arrow = "箭头", box = "方框", cover = "实心遮盖", text = "文字", step = "序号", crop = "裁剪"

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
    fileprivate let viewport: CGRect
    var result: CGRect { tool == .crop ? box.integral : viewport }
    private var box: CGRect {
        CGRect(x: start.x, y: start.y, width: end.x - start.x, height: end.y - start.y).standardized
    }
    fileprivate var isStep: Bool { tool == .step }

    static let maxCharacters = 80
    static func validCaption(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.prefix(maxCharacters + 1).count <= maxCharacters,
              trimmed.rangeOfCharacter(from: .newlines) == nil else { return nil }
        return trimmed
    }

    init?(_ tool: Tool, color: PixelColor, start: CGPoint, end: CGPoint, canvas: CGSize, pixels: CGSize,
          viewport: CGRect? = nil, caption: String = "", step: Int = 1, labelSize: LabelSize = .regular) {
        let full = CGRect(origin: .zero, size: pixels)
        let area = viewport ?? full
        guard canvas.width > 0, canvas.height > 0, pixels.width > 0, pixels.height > 0,
              canvas.width.isFinite, canvas.height.isFinite, pixels.width.isFinite, pixels.height.isFinite,
              !area.isEmpty, area == area.integral, full.contains(area),
              (0...canvas.width).contains(start.x), (0...canvas.height).contains(start.y),
              end.x.isFinite, end.y.isFinite else { return nil }
        func pixel(_ point: CGPoint) -> CGPoint {
            // 先换算，再限制到原图边界。画布含小数时，向外取整不能多出一行或一列。
            CGPoint(x: area.minX + min(max(point.x, 0) * area.width / canvas.width, area.width),
                    y: area.minY + min(max(point.y, 0) * area.height / canvas.height, area.height))
        }
        let a = pixel(start), b = pixel(end)
        self.viewport = area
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
        if tool == .crop {
            guard result != area, area.contains(result) else { return nil }
        }
    }

    // MARK: - 左上角为原点。遮盖向外取整到整像素，固定不透明度，避免边缘混入被遮盖内容。
    func draw(in context: CGContext) {
        guard tool != .crop else { return }
        context.saveGState()
        defer { context.restoreGState() }
        let ink = CGColor(srgbRed: CGFloat(color.red) / 255, green: CGFloat(color.green) / 255,
                          blue: CGFloat(color.blue) / 255, alpha: 1)
        context.setFillColor(ink)
        context.setStrokeColor(ink)
        let line = max(2, min(viewport.width, viewport.height) / 160)
        context.setLineWidth(line)
        let dx = end.x - start.x, dy = end.y - start.y
        switch tool {
        case .crop: break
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

    // MARK: - 新标签以松手处为中心，贴边时移入当前选区。旧标签保留添加时的位置。
    private func drawLabel(in context: CGContext) {
        let em = max(16, min(viewport.width, viewport.height) / 26) * labelSize.scale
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
        let scale = min(1, viewport.width / width, viewport.height / height)
        let x = min(max(end.x, viewport.minX + width * scale / 2), viewport.maxX - width * scale / 2)
        let y = min(max(end.y, viewport.minY + height * scale / 2), viewport.maxY - height * scale / 2)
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
    var viewport: CGRect? { marks.last?.result }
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

    // MARK: - 裁剪只改变画布的可见区域。底图与笔画使用同一变换，预览不为每次裁剪分配新位图。
    func drawPreview(_ preview: PinnedImage.Preview, in context: CGContext, size: CGSize,
                     pending: AnnotationMark? = nil) {
        guard size.width > 0, size.height > 0 else { return }
        let full = CGRect(origin: .zero, size: preview.pixels)
        let area = viewport ?? full
        let scale = size.width / area.width
        context.saveGState()
        defer { context.restoreGState() }
        context.scaleBy(x: scale, y: size.height / area.height)
        context.translateBy(x: -area.minX, y: -area.minY)
        context.saveGState()
        context.translateBy(x: 0, y: full.height)
        context.scaleBy(x: 1, y: -1)
        context.draw(preview.image, in: full)
        context.restoreGState()
        for mark in marks { mark.draw(in: context) }
        guard let pending else { return }
        if pending.result == area {
            pending.draw(in: context)
        } else {
            context.addRects([area, pending.result])
            context.setFillColor(gray: 0, alpha: 0.52)
            context.fillPath(using: .evenOdd)
            context.setStrokeColor(gray: 1, alpha: 1)
            context.stroke(pending.result, width: 1.5 / scale)
        }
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
        guard let output = marks.last?.result else { throw ImageExportError.encode }
        let raster = try autoreleasepool {
            try ImageExport().raster(source.readData()) { context in
                let pixels = CGSize(width: context.width, height: context.height)
                var area = CGRect(origin: .zero, size: pixels)
                context.translateBy(x: 0, y: pixels.height)
                context.scaleBy(x: 1, y: -1)
                for mark in marks {
                    guard mark.pixels == pixels, mark.viewport == area else { throw PinError.file }
                    try Task.checkCancellation()
                    mark.draw(in: context)
                    area = mark.result
                }
            }
        }
        try Task.checkCancellation()
        let bounds = CGRect(x: 0, y: 0, width: raster.width, height: raster.height)
        guard let image = output == bounds ? raster : raster.cropping(to: output),
              let data = PinnedImage.png(image) else { throw ImageExportError.encode }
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
