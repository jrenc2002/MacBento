/**
 * [INPUT]: PinnedImage 按文件身份、方向与像素预算给出首帧的八位 sRGB 预览。
 * [OUTPUT]: ImagePalette 提供预览坐标、去预乘后的色值、不透明度与最多五个主色建议。
 * [POS]: Pixel 的像素边界。预览和取样共享同一份字节。串行解码，整张原图不进入页面。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics
import Foundation

struct ImagePalette: Sendable {
    struct Point: Equatable, Sendable {
        let x, y: Int
    }

    struct Sample: Equatable, Sendable {
        let color: PixelColor
        let alpha: UInt8
    }

    let image: CGImage
    let suggestions: [PixelColor]
    private let pixels: Data

    init(preview: CGImage) throws {
        try Task.checkCancellation()
        // 只接受 PinnedImage 生成的紧凑 RGBA 位图。复用导出的字节，避免长期保留两份预览。
        let width = preview.width, height = preview.height
        guard width > 0, height > 0, width <= PinnedImage.maxEdge, height <= PinnedImage.maxEdge,
              width * height <= PinnedImage.maxPixels, preview.bytesPerRow == width * 4,
              preview.bitsPerComponent == 8, preview.bitsPerPixel == 32,
              preview.alphaInfo == .premultipliedLast, preview.colorSpace?.name == CGColorSpace.sRGB,
              !preview.bitmapInfo.contains(.byteOrder32Little),
              let space = preview.colorSpace, let data = preview.dataProvider?.data,
              CFDataGetLength(data) >= preview.bytesPerRow * height,
              let source = CGDataProvider(data: data),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: preview.bytesPerRow, space: space, bitmapInfo: preview.bitmapInfo,
                                  provider: source, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { throw PinError.format }
        self.image = image
        pixels = Data(referencing: data as NSData)
        suggestions = try Self.dominantColors(in: data, width: width, height: height)
    }

    var center: Point { Point(x: image.width / 2, y: image.height / 2) }

    // MARK: - 预览、标记与点击都使用左上角原点。适配容器后，留白和边界外不取样。
    func frame(in size: CGSize) -> CGRect {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { return .zero }
        let scale = min(size.width / CGFloat(image.width), size.height / CGFloat(image.height))
        let width = CGFloat(image.width) * scale, height = CGFloat(image.height) * scale
        return CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
    }

    func point(at location: CGPoint, in frame: CGRect) -> Point? {
        guard frame.width > 0, frame.height > 0, location.x >= frame.minX, location.x < frame.maxX,
              location.y >= frame.minY, location.y < frame.maxY else { return nil }
        let x = (location.x - frame.minX) / frame.width * CGFloat(image.width)
        let y = (location.y - frame.minY) / frame.height * CGFloat(image.height)
        guard x.isFinite, y.isFinite else { return nil }
        return Point(x: min(Int(x), image.width - 1), y: min(Int(y), image.height - 1))
    }

    func contains(_ point: Point) -> Bool {
        (0..<image.width).contains(point.x) && (0..<image.height).contains(point.y)
    }

    func sample(_ point: Point) -> Sample? {
        guard contains(point) else { return nil }
        return pixels.withUnsafeBytes { bytes in
            guard let raw = bytes.bindMemory(to: UInt8.self).baseAddress else { return nil }
            return Self.sample(raw + (point.y * image.width + point.x) * 4)
        }
    }

    private static func sample(_ rgba: UnsafePointer<UInt8>) -> Sample? {
        let alpha = Int(rgba[3])
        guard alpha > 0 else { return nil }
        func channel(_ value: UInt8) -> UInt8 {
            UInt8(clamping: (Int(value) * 255 + alpha / 2) / alpha)
        }
        let color = PixelColor(red: channel(rgba[0]), green: channel(rgba[1]), blue: channel(rgba[2]))
        return Sample(color: color, alpha: rgba[3])
    }

    // MARK: - 每通道取高四位分组。按不透明度加权，透明区域不占主色名额。
    private struct Bucket {
        var weight = 0, red = 0, green = 0, blue = 0

        mutating func add(_ sample: Sample) {
            let alpha = Int(sample.alpha)
            weight += alpha
            red += Int(sample.color.red) * alpha
            green += Int(sample.color.green) * alpha
            blue += Int(sample.color.blue) * alpha
        }

        var average: PixelColor {
            func component(_ sum: Int) -> UInt8 { UInt8((sum + weight / 2) / weight) }
            return PixelColor(red: component(red), green: component(green), blue: component(blue))
        }
    }

    private static func dominantColors(in data: CFData, width: Int, height: Int) throws -> [PixelColor] {
        guard let raw = CFDataGetBytePtr(data) else { throw PinError.format }
        var groups = [Bucket](repeating: Bucket(), count: 4096)
        for y in 0..<height {
            try Task.checkCancellation()
            for x in 0..<width {
                guard let pixel = sample(raw + (y * width + x) * 4) else { continue }
                let c = pixel.color
                let index = Int(c.red >> 4) * 256 + Int(c.green >> 4) * 16 + Int(c.blue >> 4)
                groups[index].add(pixel)
            }
        }
        let ranked = groups.indices.filter { groups[$0].weight > 0 }.sorted {
            let a = groups[$0].weight, b = groups[$1].weight
            return a == b ? $0 < $1 : a > b
        }
        var colors: [PixelColor] = []
        for index in ranked {
            let next = groups[index].average
            // 临近分组可能在边界产生几乎相同的颜色。每个通道都差不到 10% 时只留前者。
            if colors.contains(where: {
                abs(Int($0.red) - Int(next.red)) < 26 && abs(Int($0.green) - Int(next.green)) < 26 &&
                    abs(Int($0.blue) - Int(next.blue)) < 26
            }) { continue }
            colors.append(next)
            if colors.count == 5 { break }
        }
        return colors
    }
}

actor ImagePaletteReader {
    static let shared = ImagePaletteReader()

    func read(_ file: PinnedImage) throws -> ImagePalette {
        try autoreleasepool { try ImagePalette(preview: file.load()) }
    }
}
