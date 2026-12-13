/**
 * [INPUT]: 本地文件地址、用户主动粘贴的图片字节或 ScreenRegion 的单帧。Image I/O 提供方向和尺寸。
 * [OUTPUT]: TextScanner 在后台识别中英文。文字和二维码共用 Vision 的请求执行与取消。
 * [POS]: TextScan 的识别边界。串行解码首帧，向调用方返回结果，不缓存图片或文字。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation
import ImageIO
import Vision

enum TextScanError: String, LocalizedError {
    case invalidImage = "无法读取这张图片。请换一张清晰的本地图片。"
    case tooLarge = "图片过大。请先裁剪需要识别的区域。"
    case noText = "没有识别到文字。请放大文字或换一张更清晰的图片。"
    case recognition = "系统无法识别这张图片。请稍后重试。"

    var errorDescription: String? { rawValue }
}

enum TextScanSource: Sendable {
    case file(URL)
    case bytes(Data)
    case screen(CGImage)

    // MARK: - 直接从图片源下采样。宽屏保留细节，方形图的解码预算限在约一千万像素。
    func decodedImage() throws -> CGImage {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        var scopedURL: URL?
        defer { scopedURL?.stopAccessingSecurityScopedResource() }
        let image: CGImageSource?
        switch self {
        case .screen(let frame):
            guard frame.width > 0, frame.height > 0,
                  max(frame.width, frame.height) <= ScreenRegion.maxSide,
                  frame.width * frame.height <= ScreenRegion.maxPixels else { throw TextScanError.tooLarge }
            return frame
        case .file(let url):
            guard url.isFileURL, (url.host ?? "").isEmpty else { throw TextScanError.invalidImage }
            if url.startAccessingSecurityScopedResource() { scopedURL = url }
            image = CGImageSourceCreateWithURL(url as CFURL, options)
        case .bytes(let data):
            image = CGImageSourceCreateWithData(data as CFData, options)
        }
        guard let image, CGImageSourceGetCount(image) > 0,
              let info = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int,
              let height = info[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { throw TextScanError.invalidImage }
        let pixels = Double(width) * Double(height)
        guard pixels <= 100_000_000 else { throw TextScanError.tooLarge }
        let scale = min(1, sqrt(Double(ScreenRegion.maxPixels) / pixels))
        let limit = min(ScreenRegion.maxSide, Int(Double(max(width, height)) * scale))
        let settings: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: limit,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(image, 0, settings as CFDictionary) else {
            throw TextScanError.invalidImage
        }
        return thumbnail
    }
}

actor TextScanner {
    func recognize(_ source: TextScanSource) async throws -> String {
        try Task.checkCancellation()
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
        try await perform(request, on: source)
        return try Self.lines(from: request.results?.compactMap { $0.topCandidates(1).first?.string } ?? [])
    }

    func perform(_ request: VNImageBasedRequest, on source: TextScanSource) async throws {
        try Task.checkCancellation()
        let image = try autoreleasepool { try source.decodedImage() }
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            do {
                try autoreleasepool {
                    let handler = VNImageRequestHandler(cgImage: image, options: [:])
                    try handler.perform([request])
                }
            } catch {
                try Task.checkCancellation()
                throw TextScanError.recognition
            }
            try Task.checkCancellation()
        } onCancel: {
            request.cancel()
        }
    }

    static func lines(from candidates: [String]) throws -> String {
        let lines = candidates.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { throw TextScanError.noText }
        return lines.joined(separator: "\n")
    }
}
