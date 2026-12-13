/**
 * [INPUT]: 接收 .cube 文本、采集帧、选区、输出尺寸和逐窗口视频滤镜
 * [OUTPUT]: StreamCube 校验色表，StreamImage 让绘制和指针定位共用选区、朝向与缩放变换。色表与视频滤镜仅作用于绘制
 * [POS]: 串流的纯图像变换层，与采集权限及窗口生命周期无关
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreImage
import Foundation

struct StreamCube {
    let name: String
    let dimension: Int
    let data: Data

    enum Issue: LocalizedError {
        case size, format, domain

        var errorDescription: String? {
            switch self {
            case .size: return "请选择不超过 16 MB 的 .cube 文件。"
            case .format: return "需要完整的三维色表，每边 2 至 65 个采样点。"
            case .domain: return "色表的输入范围必须是 0 到 1。"
            }
        }
    }

    static func load(_ url: URL) async throws -> Self {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let limit = 16 * 1024 * 1024
        guard let bytes = try file.read(upToCount: limit + 1), bytes.count <= limit else { throw Issue.size }
        guard let text = String(data: bytes, encoding: .utf8) else { throw Issue.format }
        return try Self(name: url.lastPathComponent, text: text)
    }

    init(name: String, text: String) throws {
        var side = 0
        var rgba: [Float] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let fields = line.prefix(while: { $0 != "#" }).split(whereSeparator: \.isWhitespace)
            guard let key = fields.first else { continue }
            switch key {
            case "TITLE": continue
            case "LUT_3D_SIZE":
                guard side == 0, fields.count == 2, let n = Int(fields[1]),
                      (2...65).contains(n) else { throw Issue.format }
                side = n
                rgba.reserveCapacity(n * n * n * 4)
            case "DOMAIN_MIN", "DOMAIN_MAX":
                let value: Float = key == "DOMAIN_MIN" ? 0 : 1
                guard fields.count == 4, fields.dropFirst().allSatisfy({ Float($0) == value })
                    else { throw Issue.domain }
            default:
                guard fields.count == 3, rgba.count < side * side * side * 4 else { throw Issue.format }
                for field in fields {
                    guard let number = Float(field), number.isFinite else { throw Issue.format }
                    rgba.append(number)
                }
                rgba.append(1)
            }
        }
        guard side > 0, rgba.count == side * side * side * 4 else { throw Issue.format }
        self.name = name
        dimension = side
        data = rgba.withUnsafeBytes { Data($0) }
    }
}

struct StreamImage {
    enum ColorMode: String, CaseIterable {
        case original = "原色", mono = "灰度", invert = "反色", vivid = "鲜艳", custom = "自定色表"
    }

    static let zoomRange: ClosedRange<CGFloat> = 0.25...4
    static let rotations = [0, 90, 180, 270]

    enum Scale: String, CaseIterable, Codable {
        case fit, fill, stretch, direct, integer

        var title: String {
            switch self {
            case .fit: "完整显示"
            case .fill: "裁切填充"
            case .stretch: "拉伸填满"
            case .direct: "像素直映（1∶1）"
            case .integer: "整数倍放大"
            }
        }

        var pixelAligned: Bool { self == .direct || self == .integer }
    }

    var scale = Scale.fit
    var zoom: CGFloat = 1
    var anchor = StreamAnchor.center
    var crop: StreamCrop?
    var flipX = false
    var flipY = false
    var rotation = 0
    var color: ColorMode = .original
    var cube: StreamCube?
    var filters = StreamVideoFilters()

    func transform(from source: CGRect, to target: CGRect) -> CGAffineTransform {
        let x = target.width / source.width, y = target.height / source.height
        let sx: CGFloat
        let sy: CGFloat
        switch scale {
        case .direct: sx = 1; sy = 1
        case .integer: sx = max(1, floor(min(x, y))); sy = sx
        case .fit: sx = min(x, y) * zoom; sy = sx
        case .fill: sx = max(x, y) * zoom; sy = sx
        case .stretch: sx = x * zoom; sy = y * zoom
        }
        let size = CGSize(width: source.width * sx, height: source.height * sy)
        var origin = anchor.origin(of: size, in: target)
        if scale.pixelAligned {
            origin = CGPoint(x: floor(origin.x), y: floor(origin.y))
        }
        return CGAffineTransform(translationX: origin.x, y: origin.y)
            .scaledBy(x: flipX ? -sx : sx, y: flipY ? -sy : sy)
            .translatedBy(x: -(flipX ? source.maxX : source.minX), y: -(flipY ? source.maxY : source.minY))
    }

    func selection(in input: CIImage) -> CIImage {
        crop.map { input.cropped(to: $0.pixels(in: input.extent)) } ?? input
    }

    var orientation: CGImagePropertyOrientation {
        switch rotation {
        case 90: .right
        case 180: .down
        case 270: .left
        default: .up
        }
    }

    func render(_ input: CIImage, in bounds: CGRect) -> CIImage {
        let selected = selection(in: input)
        let rotated = orientation == .up ? selected : selected.oriented(orientation)
        let sampled = scale.pixelAligned ? rotated.samplingNearest() : rotated
        let image = sampled.transformed(by: transform(from: sampled.extent, to: bounds))
        let adjusted: CIImage
        switch color {
        case .original: adjusted = image
        case .mono: adjusted = image.applyingFilter("CIColorControls", parameters: ["inputSaturation": 0])
        case .vivid: adjusted = image.applyingFilter("CIColorControls", parameters: ["inputSaturation": 1.4])
        case .invert: adjusted = image.applyingFilter("CIColorInvert")
        case .custom:
            if let cube {
                adjusted = image.applyingFilter("CIColorCube", parameters: [
                    "inputCubeDimension": cube.dimension, "inputCubeData": cube.data
                ])
            } else {
                adjusted = image
            }
        }
        let filtered = filters.apply(to: adjusted)
        return filtered.composited(over: CIImage(color: .black)).cropped(to: bounds)
    }
}
