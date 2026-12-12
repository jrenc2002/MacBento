/**
 * [INPUT]: 内存中的中英文、网址、合成二维码及空白图。
 * [OUTPUT]: 验证黑白像素、白边、UTF-8 容量、PNG 回读、多个结果及取消。
 * [POS]: TextScan 的二维码往返测试。直接调用 Core Image 和 Vision，不访问文件、剪贴板或网络。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreFoundation
import CoreGraphics
import XCTest
@testable import MacBento

final class QRCodeTests: XCTestCase {
    func testBlackAndWhiteIntegerGridWithFourClearCells() throws {
        let code = try QRCodeImage("MacBento")
        let image = code.image
        XCTAssertEqual(image.width, image.height)
        XCTAssertLessThanOrEqual(image.width, 1024)
        XCTAssertEqual(image.width % code.gridSize, 0)
        XCTAssertEqual(image.bitsPerPixel, 8)
        let scale = image.width / code.gridSize
        let border = 4 * scale
        let data = try XCTUnwrap(image.dataProvider?.data)
        defer { withExtendedLifetime(data) {} }
        let pixels = try XCTUnwrap(CFDataGetBytePtr(data))
        var foundBlack = false
        for y in 0..<image.height {
            for x in 0..<image.width {
                let value = pixels[y * image.bytesPerRow + x]
                let corner = (y / scale * scale) * image.bytesPerRow + x / scale * scale
                guard (value == 0 || value == 255), pixels[corner] == value else {
                    XCTFail("二维码像素不是整格黑白色")
                    return
                }
                if value == 0 {
                    foundBlack = true
                    if min(x, y, image.width - 1 - x, image.height - 1 - y) < border {
                        XCTFail("二维码白边不足四格")
                        return
                    }
                }
            }
        }
        XCTAssertTrue(foundBlack)
    }

    func testPNGTextAndURLRoundTrip() async throws {
        let scanner = TextScanner()
        for value in ["中文测试 · MacBento\n第二行", "https://example.invalid/path?q=one&next=two"] {
            let code = try await scanner.generateQRCode(value)
            let results = try await scanner.readQRCodes(.bytes(code.png))
            XCTAssertEqual(results, [value])
        }
    }

    func testTwoCodesInOneImage() async throws {
        let values = ["MacBento-A", "MacBento-B"]
        let images = try values.map { try QRCodeImage($0).image }
        let data = try combinedPNG(images)
        let results = try await TextScanner().readQRCodes(.bytes(data))
        XCTAssertEqual(results.sorted(), values)
    }

    func testBlankImageHasNoResult() async throws {
        let data = try combinedPNG([])
        do {
            _ = try await TextScanner().readQRCodes(.bytes(data))
            XCTFail("空白图不应识别出二维码")
        } catch { XCTAssertEqual(error as? QRCodeError, .noCode) }
    }

    func testEmptyAndExcessUTF8Bytes() {
        XCTAssertThrowsError(try QRCodeImage("")) { XCTAssertEqual($0 as? QRCodeError, .empty) }
        let oversized = String(repeating: "图", count: QRCodeImage.maxBytes / 3 + 1)
        XCTAssertThrowsError(try QRCodeImage(oversized)) { XCTAssertEqual($0 as? QRCodeError, .tooLong) }
    }

    func testCancellationBeforeImageDecoding() async {
        let work = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await TextScanner().readQRCodes(.bytes(Data()))
        }
        do {
            _ = try await work.value
            XCTFail("取消后不应继续识别")
        } catch { XCTAssertTrue(error is CancellationError) }
    }

    private func combinedPNG(_ images: [CGImage]) throws -> Data {
        let width = max(512, images.reduce(0) { $0 + $1.width })
        let height = images.map(\.height).max() ?? 512
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                              bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                                              bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        var left = 0
        for image in images {
            context.draw(image, in: CGRect(x: left, y: 0, width: image.width, height: image.height))
            left += image.width
        }
        return try QRCodeImage.encodePNG(XCTUnwrap(context.makeImage()))
    }
}
