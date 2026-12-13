/**
 * [INPUT]: 接收用户选择的本地图片，或 CaptureController 核验过的最近截图。Image I/O 提供真实格式、方向和尺寸。
 * [OUTPUT]: PinnedImage 核实并读取原图。置顶只解码首帧。截图标注要求单帧并使用方向修正后的原始尺寸。PNG 复制不带路径。
 * [POS]: 置顶与图片转换共用的文件边界。登记时只记文件身份。打开后先查文件大小，再串行解码。浮窗只持有小图。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum PinError: String, LocalizedError {
    case file = "无法读取本地图片。原文件已更改时，请重新选择。"
    case format = "请选择完整的 PNG、JPEG、TIFF 或 HEIC 图片。"
    case size = "图片超过 64 MiB 或 3600 万像素。请先裁剪或缩小。"
    case busy = "请先结束采集，再置顶图片。"

    var errorDescription: String? { rawValue }
}

struct PinnedImage: Sendable {
    static let formats: [UTType] = [.png, .jpeg, .tiff, .heic]
    static let maxBytes = 64 * 1024 * 1024
    static let maxEdge = 2048
    static let maxPixels = 2_000_000
    private let file: URL
    private let expected: Identity?

    // MARK: - 记录成功截图的文件身份，拒绝用同名替换文件冒充原截图。
    private struct Identity: Equatable, Sendable {
        let device: dev_t
        let inode: ino_t
        let size: off_t
        let seconds: Int
        let nanoseconds: Int

        init(_ value: stat) throws {
            guard value.st_mode & S_IFMT == S_IFREG, value.st_size > 0 else { throw PinError.file }
            device = value.st_dev
            inode = value.st_ino
            size = value.st_size
            seconds = value.st_mtimespec.tv_sec
            nanoseconds = value.st_mtimespec.tv_nsec
        }
    }

    init(_ url: URL) {
        file = url
        expected = nil
    }

    init?(screenshot url: URL) {
        guard url.isFileURL, (url.host ?? "").isEmpty else { return nil }
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0, let identity = try? Identity(metadata) else { return nil }
        file = url
        expected = identity
    }

    func load() throws -> CGImage { try Self.preview(readData()) }

    func readData() throws -> Data {
        try Task.checkCancellation()
        guard file.isFileURL, (file.host ?? "").isEmpty else { throw PinError.file }
        let scoped = file.startAccessingSecurityScopedResource()
        defer { if scoped { file.stopAccessingSecurityScopedResource() } }
        guard let values = try? file.resourceValues(forKeys: [.volumeIsLocalKey, .isRegularFileKey]),
              values.volumeIsLocal == true, values.isRegularFile == true else { throw PinError.file }
        let fd = open(file.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw PinError.file }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        func identity() throws -> Identity {
            var status = stat()
            guard fstat(fd, &status) == 0 else { throw PinError.file }
            return try Identity(status)
        }
        let before = try identity()
        guard expected == nil || expected == before else { throw PinError.file }
        guard before.size <= Self.maxBytes else { throw PinError.size }
        guard let data = try? handle.read(upToCount: Int(before.size)),
              data.count == before.size, try identity() == before else { throw PinError.file }
        try Task.checkCancellation()
        return data
    }

    // MARK: - 长条图片受边长限制，普通图片按像素数分配解码预算。
    static func edge(width: Int, height: Int) throws -> Int {
        guard width > 0, height > 0 else { throw PinError.format }
        let pixels = Double(width) * Double(height)
        guard pixels <= 36_000_000 else { throw PinError.size }
        let scale = min(1, sqrt(Double(maxPixels) / pixels))
        return min(maxEdge, Int(Double(max(width, height)) * scale))
    }

    struct Preview: Sendable {
        let image: CGImage
        let pixels: CGSize
    }

    static func preview(_ data: Data) throws -> CGImage {
        try sizedPreview(data, singleFrame: false).image
    }

    static func sizedPreview(_ data: Data, singleFrame: Bool) throws -> Preview {
        guard data.count <= maxBytes else { throw PinError.size }
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
              let type = CGImageSourceGetType(source),
              formats.contains(where: { $0.identifier == type as String }),
              CGImageSourceGetCount(source) > 0,
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int,
              let height = info[kCGImagePropertyPixelHeight] as? Int else { throw PinError.format }
        let limit = try edge(width: width, height: height)
        if singleFrame && CGImageSourceGetCount(source) != 1 { throw ImageExportError.frames }
        let thumbnail: [CFString: Any] = [
            kCGImageSourceThumbnailMaxPixelSize: limit,
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnail as CFDictionary),
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
              image.width <= maxEdge, image.height <= maxEdge else { throw PinError.format }
        // Image I/O 对短边向上取整。独立的八位位图同时切断与源文件和元数据的联系。
        let w = min(image.width, maxPixels / max(1, image.height))
        let h = image.height
        guard w > 0, h > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let bitmap = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                     bytesPerRow: w * 4, space: space,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw PinError.format
        }
        bitmap.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let result = bitmap.makeImage() else { throw PinError.format }
        let swapped = (5...8).contains(info[kCGImagePropertyOrientation] as? Int ?? 1)
        let pixels = CGSize(width: swapped ? height : width, height: swapped ? width : height)
        return Preview(image: result, pixels: pixels)
    }

    static func png(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let output = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(output, image, nil)
        return CGImageDestinationFinalize(output) ? data as Data : nil
    }
}

actor PinDecoder {
    func read(_ source: PinnedImage) throws -> CGImage {
        try autoreleasepool { try source.load() }
    }
}
