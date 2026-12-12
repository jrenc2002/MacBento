/**
 * [INPUT]: 内存中的合成图片、模拟识别文本和取消信号。
 * [OUTPUT]: 核对图片方向、缩放、文本顺序、错误提示与取消。无需用户图片或剪贴板。
 * [POS]: TextScan 的离线测试。通过 Image I/O 构造首帧，独立检验解码和本机识别。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreText
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import MacBento

final class TextScanTests: XCTestCase {
    private func sample(width: Int = 960, height: Int = 160, orientation: Int = 1,
                        text: String = "") throws -> Data {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                              bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        if !text.isEmpty {
            context.setFillColor(gray: 0, alpha: 1)
            context.textPosition = CGPoint(x: 48, y: 56)
            let font = CTFontCreateWithName("PingFangSC-Medium" as CFString, 64, nil)
            let string = NSAttributedString(string: text, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font
            ])
            CTLineDraw(CTLineCreateWithAttributedString(string), context)
        }
        let bytes = NSMutableData()
        let sink = try XCTUnwrap(CGImageDestinationCreateWithData(
            bytes as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(sink, try XCTUnwrap(context.makeImage()), [
            kCGImagePropertyOrientation: orientation
        ] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(sink))
        return bytes as Data
    }

    func testOrientationAndDecodingBound() throws {
        let rotated = try TextScanSource.bytes(sample(orientation: 6)).decodedImage()
        XCTAssertEqual(rotated.width, 160)
        XCTAssertEqual(rotated.height, 960)
        let wide = try TextScanSource.bytes(sample(width: 8192, height: 128)).decodedImage()
        XCTAssertEqual(wide.width, 4096)
        XCTAssertEqual(wide.height, 64)
    }

    func testMalformedAndRemoteInputsRejected() throws {
        let remote = try XCTUnwrap(URL(string: "https://example.invalid/photo.png"))
        for source in [TextScanSource.bytes(Data([42, 0])), .file(remote)] {
            XCTAssertThrowsError(try source.decodedImage()) { error in
                XCTAssertEqual(error as? TextScanError, .invalidImage)
            }
        }
    }

    func testMixedLanguageLineOrder() throws {
        XCTAssertEqual(try TextScanner.lines(from: ["  第一行 ", "", " Hello  Mac \n", "第二行"]),
                       "第一行\nHello  Mac\n第二行")
        XCTAssertThrowsError(try TextScanner.lines(from: ["", "\n  "])) { error in
            XCTAssertEqual(error as? TextScanError, .noText)
        }
    }

    func testCancelledRequestAvoidsReadingData() async {
        let work = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await TextScanner().recognize(.bytes(Data()))
        }
        do {
            _ = try await work.value
            XCTFail("取消后不应继续识别")
        } catch { XCTAssertTrue(error is CancellationError) }
    }

    func testSyntheticChineseAndEnglish() async throws {
        let source = TextScanSource.bytes(try sample(text: "测试文字  Hello Mac"))
        let text = try await TextScanner().recognize(source)
        let compact = text.filter { !$0.isWhitespace }
        XCTAssertTrue(compact.contains("测试文字"), text)
        XCTAssertTrue(compact.localizedCaseInsensitiveContains("HelloMac"), text)
    }
}
