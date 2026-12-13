/**
 * [INPUT]: Core Image 接收 UTF-8 字节。TextScanner 向 Vision 提供方向校正后的图片首帧或选区单帧。
 * [OUTPUT]: QRCodeImage 提供同一幅黑白图的预览和 PNG。TextScanner 返回图片内所有可读二维码的纯文本。
 * [POS]: TextScan 的二维码编解码层。生成与识别按需执行，不引用相机、剪贴板或文件选择器。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

enum QRCodeError: String, LocalizedError {
    case empty = "请先输入文字或网址。"
    case tooLong = "内容超过二维码容量，请缩短文字。"
    case render = "无法生成二维码，请调整内容后重试。"
    case noCode = "没有找到可读的二维码。请保留完整白边，或裁剪后重试。"
    case noText = "找到了二维码，但其中没有可读取的文字。"

    var errorDescription: String? { rawValue }
}

struct QRCodeImage {
    // M 级纠错下，第 40 版二维码的字节模式容量。
    static let maxBytes = 2331
    static let margin = 4
    let image: CGImage
    let png: Data
    let gridSize: Int

    init(_ text: String) throws {
        guard !text.isEmpty else { throw QRCodeError.empty }
        guard text.utf8.count <= Self.maxBytes else { throw QRCodeError.tooLong }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { throw QRCodeError.render }
        let renderer = CIContext(options: [.useSoftwareRenderer: true, .cacheIntermediates: false])
        guard let modules = renderer.createCGImage(output, from: output.extent),
              modules.width == modules.height else { throw QRCodeError.render }

        // 每格用相同数量的像素绘制，避免插值产生灰边。额外保留四格白边。
        gridSize = modules.width + Self.margin * 2
        let scale = 1024 / gridSize
        let side = gridSize * scale
        guard scale > 0, let bitmap = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                               bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                                               bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
            throw QRCodeError.render
        }
        let bounds = CGRect(x: 0, y: 0, width: side, height: side)
        let inset = CGFloat(Self.margin * scale)
        bitmap.setFillColor(gray: 1, alpha: 1)
        bitmap.fill(bounds)
        bitmap.interpolationQuality = .none
        bitmap.setShouldAntialias(false)
        bitmap.draw(modules, in: bounds.insetBy(dx: inset, dy: inset))
        guard let result = bitmap.makeImage() else { throw QRCodeError.render }
        image = result
        png = try Self.encodePNG(result)
    }

    static func encodePNG(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let output = CGImageDestinationCreateWithData(
            data as CFMutableData, UTType.png.identifier as CFString, 1, nil
        ) else { throw QRCodeError.render }
        CGImageDestinationAddImage(output, image, nil)
        guard CGImageDestinationFinalize(output) else { throw QRCodeError.render }
        return data as Data
    }
}

extension TextScanner {
    func generateQRCode(_ text: String) throws -> QRCodeImage {
        try Task.checkCancellation()
        return try autoreleasepool { try QRCodeImage(text) }
    }

    func readQRCodes(_ source: TextScanSource) async throws -> [String] {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        try await perform(request, on: source)
        guard let results = request.results, !results.isEmpty else { throw QRCodeError.noCode }
        let strings = results.compactMap { observation in
            // 优先按原始 UTF-8 字节还原中英文。其他字符集交给系统解码。
            observation.payloadData.flatMap { String(data: $0, encoding: .utf8) } ?? observation.payloadStringValue
        }.filter { !$0.isEmpty }
        guard !strings.isEmpty else { throw QRCodeError.noText }
        return strings
    }
}
