/**
 * [INPUT]: 用户选择的单帧图片字节、最长边和压缩质量。Image I/O 提供方向和目标编码器。截图标注可传入绘图操作。
 * [OUTPUT]: ImageExport 校验源图，按需缩小，在同一张八位 sRGB 位图上叠加标注或直接交付转换结果。
 * [POS]: Images 的像素转换边界。独立位图只保留像素，文件访问与取消后的清理由 ImageExportBatch 负责。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum ImageExportError: String, LocalizedError {
    case frames = "只支持单张静态图片。"
    case options = "请检查最长边和压缩质量。"
    case folder = "请选择可写的本地文件夹。"
    case encode = "系统无法按所选格式编码此图。"
    case write = "无法保存图片。请检查文件名、权限和剩余空间。"

    var errorDescription: String? { rawValue }
}

struct ImageExport: Sendable {
    enum Format: String, CaseIterable, Sendable {
        case png = "PNG", jpeg = "JPEG", heic = "HEIC"

        var type: UTType {
            switch self {
            case .png: .png
            case .jpeg: .jpeg
            case .heic: .heic
            }
        }

        static func available() -> [Format] {
            let types = CGImageDestinationCopyTypeIdentifiers() as? [String] ?? []
            return allCases.filter { types.contains($0.type.identifier) }
        }
    }

    var format: Format = .png
    var longestSide: Int?
    var quality = 0.85

    // MARK: - 与置顶预览共用源图预算。导出可以保留原尺寸。
    func limit(width: Int, height: Int) throws -> Int {
        _ = try PinnedImage.edge(width: width, height: height)
        let side = max(width, height)
        let limit = longestSide ?? side
        guard limit > 0, (0...1).contains(quality) else { throw ImageExportError.options }
        return min(limit, side)
    }

    func raster(_ bytes: Data, overlay: ((CGContext) throws -> Void)? = nil) throws -> CGImage {
        try Task.checkCancellation()
        guard bytes.count <= PinnedImage.maxBytes else { throw PinError.size }
        guard let source = CGImageSourceCreateWithData(bytes as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let type = CGImageSourceGetType(source),
              PinnedImage.formats.contains(where: { $0.identifier == type as String }) else {
            throw PinError.format
        }
        guard CGImageSourceGetCount(source) == 1 else { throw ImageExportError.frames }
        guard let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int,
              let height = info[kCGImagePropertyPixelHeight] as? Int else { throw PinError.format }
        let edge = try limit(width: width, height: height)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: edge,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
              max(image.width, image.height) <= edge,
              image.width * image.height <= width * height else { throw PinError.format }

        // 直接复制源图会携带原始属性。重新绘制也保证有损格式在白底上合成透明像素。
        try Task.checkCancellation()
        let alpha: CGImageAlphaInfo = format == .png ? .premultipliedLast : .noneSkipLast
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space, bitmapInfo: alpha.rawValue) else {
            throw ImageExportError.encode
        }
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        if format != .png {
            context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
            context.fill(bounds)
        }
        context.draw(image, in: bounds)
        try overlay?(context)
        guard let result = context.makeImage() else { throw ImageExportError.encode }
        return result
    }

    func write(_ image: CGImage, to consumer: CGDataConsumer) throws {
        try Task.checkCancellation()
        guard let destination = CGImageDestinationCreateWithDataConsumer(
            consumer, format.type.identifier as CFString, 1, nil
        ) else { throw ImageExportError.encode }
        let settings: [CFString: Any] = format == .png ? [:] : [kCGImageDestinationLossyCompressionQuality: quality]
        CGImageDestinationAddImage(destination, image, settings as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ImageExportError.encode }
    }
}
