/**
 * [INPUT]: 合成带方向的 TIFF、预乘透明度的八位 sRGB 像素和可暂停的内存读取任务。
 * [OUTPUT]: 验证图片方向、留白与边缘坐标、透明像素、主色权重、尺寸和离页取消。
 * [POS]: Pixel 的离线用例。只传入合成数据，不打开选图面板、不截屏、不读写剪贴板。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import MacBento

final class ImagePaletteTests: XCTestCase {
    private let red: [UInt8] = [255, 0, 0, 255]
    private let green: [UInt8] = [0, 255, 0, 255]
    private let blue: [UInt8] = [0, 0, 255, 255]
    private let white: [UInt8] = [255, 255, 255, 255]
    private let clear: [UInt8] = [0, 0, 0, 0]

    private func image(_ pixels: [[UInt8]], width: Int, alpha: CGImageAlphaInfo = .premultipliedLast) throws -> CGImage {
        let data = Data(pixels.joined())
        let source = try XCTUnwrap(CGDataProvider(data: data as CFData))
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        return try XCTUnwrap(CGImage(width: width, height: pixels.count / width,
                                     bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                     space: space, bitmapInfo: .init(rawValue: alpha.rawValue),
                                     provider: source, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
    }

    private func preview(_ pixels: [[UInt8]], width: Int) throws -> ImagePalette {
        let encoded = try XCTUnwrap(PinnedImage.png(image(pixels, width: width)))
        return try ImagePalette(preview: PinnedImage.preview(encoded))
    }

    func testTopLeftOriginAndLetterboxMapping() throws {
        let palette = try preview([red, green, blue, white], width: 2)
        let frame = palette.frame(in: CGSize(width: 180, height: 100))
        XCTAssertEqual(frame, CGRect(x: 40, y: 0, width: 100, height: 100))
        for (tap, hex) in [(CGPoint(x: 40, y: 0), "#FF0000"), (CGPoint(x: 90, y: 0), "#00FF00"),
                           (CGPoint(x: 89.9, y: 50), "#0000FF"), (CGPoint(x: 139.99, y: 99.99), "#FFFFFF")] {
            let point = try XCTUnwrap(palette.point(at: tap, in: frame))
            XCTAssertEqual(palette.sample(point)?.color.hex, hex)
        }
        for tap in [CGPoint(x: 39.9, y: 30), CGPoint(x: 140, y: 20), CGPoint(x: 41, y: 100),
                    CGPoint(x: 55, y: -1), CGPoint(x: CGFloat.nan, y: 20)] {
            XCTAssertNil(palette.point(at: tap, in: frame))
        }
        XCTAssertEqual(palette.frame(in: CGSize(width: 60, height: 180)), CGRect(x: 0, y: 60, width: 60, height: 60))
        XCTAssertEqual(palette.frame(in: .zero), .zero)
        XCTAssertNil(palette.sample(.init(x: -1, y: 1)))
        XCTAssertNil(palette.sample(.init(x: 0, y: Int.max)))
    }

    func testImageIODirectionIsAppliedBeforeReadingGrid() throws {
        let data = NSMutableData()
        let sink = try XCTUnwrap(CGImageDestinationCreateWithData(
            data, UTType.tiff.identifier as CFString, 1, nil))
        let tags = [kCGImagePropertyOrientation: 6] as CFDictionary
        CGImageDestinationAddImage(sink, try image([red, blue], width: 2), tags)
        XCTAssertTrue(CGImageDestinationFinalize(sink))
        let palette = try ImagePalette(preview: PinnedImage.preview(data as Data))
        XCTAssertEqual(palette.image.width, 1)
        XCTAssertEqual(palette.image.height, 2)
        XCTAssertEqual(palette.sample(.init(x: 0, y: 0))?.color.hex, "#FF0000")
        XCTAssertEqual(palette.sample(.init(x: 0, y: 1))?.color.hex, "#0000FF")
    }

    func testTransparentPixelsRemainUnselectableAndPartialAlphaReturnsStraightChannels() throws {
        let palette = try ImagePalette(preview: image([clear, [32, 64, 128, 128]], width: 2))
        XCTAssertNil(palette.sample(.init(x: 0, y: 0)))
        let pixel = try XCTUnwrap(palette.sample(.init(x: 1, y: 0)))
        XCTAssertEqual(pixel.alpha, 128)
        XCTAssertEqual(pixel.color.hex, "#4080FF")
        XCTAssertEqual(palette.suggestions, [pixel.color])
        XCTAssertTrue(try preview([clear, clear], width: 2).suggestions.isEmpty)
    }

    func testSuggestionsUseOpacityWeightAndKeepAdjacentBinsDistinctOnlyWhenUseful() throws {
        let faint: [UInt8] = [0, 0, 60, 60]
        let palette = try ImagePalette(preview: image([faint, faint, red, green, green, clear], width: 3))
        XCTAssertEqual(palette.suggestions.map(\.hex), ["#00FF00", "#FF0000", "#0000FF"])
        let neighbors = try ImagePalette(preview: image([[15, 15, 15, 255], [16, 16, 16, 255]], width: 2))
        XCTAssertEqual(neighbors.suggestions.map(\.hex), ["#0F0F0F"])
        let tones = try ImagePalette(preview: image([[96, 80, 16, 255], [108, 86, 20, 255]], width: 2))
        XCTAssertEqual(tones.suggestions.map(\.hex), ["#665312"])
    }

    func testTiesAreStableAndPaletteNeverExceedsFiveColors() throws {
        let samples = [red, green, blue, white, [255, 0, 255, 255], [255, 255, 0, 255]]
        let a = try ImagePalette(preview: image(samples, width: 3))
        let b = try ImagePalette(preview: image(Array(samples.reversed()), width: 3))
        XCTAssertEqual(a.suggestions.count, 5)
        XCTAssertEqual(a.suggestions, b.suggestions)
    }

    func testUnsupportedStorageRejectedAndLargeImageUsesThePreviewBudget() throws {
        XCTAssertThrowsError(try ImagePalette(preview: image([red], width: 1, alpha: .premultipliedFirst)))
        let oversize = try image([ [UInt8] ](repeating: green, count: PinnedImage.maxEdge + 30),
                                 width: PinnedImage.maxEdge + 30)
        XCTAssertThrowsError(try ImagePalette(preview: oversize))
        let bytes = try XCTUnwrap(PinnedImage.png(oversize))
        let palette = try ImagePalette(preview: PinnedImage.preview(bytes))
        XCTAssertLessThanOrEqual(palette.image.width, PinnedImage.maxEdge)
        XCTAssertEqual(palette.sample(palette.center)?.color.hex, "#00FF00")
    }

    @MainActor func testLeavingPageCancelsAReadAndDiscardsItsLateResult() async throws {
        let session = ImagePaletteSession()
        let palette = try preview([red], width: 1)
        var pending: CheckedContinuation<ImagePalette, Never>?
        session.load { await withCheckedContinuation { pending = $0 } }
        for _ in 0..<100 where pending == nil { await Task.yield() }
        let continuation = try XCTUnwrap(pending)
        XCTAssertTrue(session.loading)
        session.clear()
        continuation.resume(returning: palette)
        for _ in 0..<10 { await Task.yield() }
        XCTAssertFalse(session.loading)
        XCTAssertNil(session.palette)
        XCTAssertNil(session.issue)
        session.load { palette }
        for _ in 0..<100 where session.loading { await Task.yield() }
        XCTAssertEqual(session.palette?.suggestions, palette.suggestions)
        session.clear()
        XCTAssertNil(session.palette)
    }
}
