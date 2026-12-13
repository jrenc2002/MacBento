/**
 * [INPUT]: 合成的静态图片、方向标记、拖动轨迹与临时文件。
 * [OUTPUT]: 验证箭头与方框位置、实心遮盖、撤销、缩略图到原图的坐标、文件替换和重名保护。
 * [POS]: 截图标注的离线测试。不打开面板，不读取个人图片或剪贴板。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import MacBento

final class AnnotationTests: XCTestCase {
    private let red = PixelColor(red: 255, green: 0, blue: 0)
    private let size = CGSize(width: 128, height: 64)

    private func mark(_ tool: AnnotationMark.Tool, from start: CGPoint, to end: CGPoint) throws -> AnnotationMark {
        try XCTUnwrap(AnnotationMark(tool, color: red, start: start, end: end, canvas: size, pixels: size))
    }

    private func fixture(width: Int = 128, height: Int = 64, orientation: Int = 1, frames: Int = 1) throws -> URL {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 0, green: 0, blue: 1, alpha: 0.5)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try XCTUnwrap(context.makeImage())
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("示例.tiff")
        let writer = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.tiff.identifier as CFString,
                                                                   frames, nil))
        for _ in 0..<frames {
            CGImageDestinationAddImage(writer, image, [kCGImagePropertyOrientation: orientation] as CFDictionary)
        }
        XCTAssertTrue(CGImageDestinationFinalize(writer))
        return url
    }

    func testInvalidStartsAndEmptyShapesAreIgnored() {
        for start in [CGPoint(x: -1, y: 5), CGPoint(x: 129, y: 0), CGPoint(x: 4, y: CGFloat.nan)] {
            XCTAssertNil(AnnotationMark(.cover, color: red, start: start, end: .zero, canvas: size, pixels: size))
        }
        XCTAssertNil(AnnotationMark(.arrow, color: red, start: .zero, end: .zero, canvas: size, pixels: size))
        XCTAssertNil(AnnotationMark(.box, color: red, start: .zero, end: CGPoint(x: 5, y: 0),
                                    canvas: size, pixels: size))
        XCTAssertNil(AnnotationMark(.box, color: red, start: .zero, end: CGPoint(x: 10, y: 8),
                                    canvas: .zero, pixels: size))
    }

    func testUndoAndRedoReplaceOnlyTheAbandonedBranch() throws {
        let a = try mark(.arrow, from: .zero, to: CGPoint(x: 45, y: 10))
        let b = try mark(.box, from: .zero, to: CGPoint(x: 50, y: 18))
        var history = AnnotationHistory()
        history.undo()
        history.append(a)
        history.append(b)
        history.undo()
        XCTAssertEqual(history.marks, [a])
        history.redo()
        XCTAssertEqual(history.marks, [a, b])
        history.undo()
        history.append(a)
        XCTAssertFalse(history.canRedo)
        history.redo()
        XCTAssertEqual(history.marks, [a, a])
    }

    func testReversedCoverClipsOutwardsAndLeavesNoTransparency() async throws {
        let source = try XCTUnwrap(PinnedImage(screenshot: fixture()))
        let mark = try mark(.cover, from: CGPoint(x: 24.2, y: 18.9), to: CGPoint(x: -20, y: 5.2))
        let png = try await AnnotationFile(source).png([mark])
        let image = try ImagePalette(preview: PinnedImage.preview(png))
        for point in [(0, 5), (24, 18), (12, 12)] {
            let pixel = try XCTUnwrap(image.sample(.init(x: point.0, y: point.1)))
            XCTAssertEqual(pixel.alpha, 255)
            XCTAssertEqual(pixel.color, red)
        }
        for point in [(0, 4), (25, 18), (10, 19), (12, 50)] {
            XCTAssertLessThan(try XCTUnwrap(image.sample(.init(x: point.0, y: point.1))).alpha, 150)
        }
    }

    func testArrowShaftAndBoxOutlineUseTopLeftCoordinates() async throws {
        let source = try XCTUnwrap(PinnedImage(screenshot: fixture()))
        let arrow = try mark(.arrow, from: CGPoint(x: 10, y: 15), to: CGPoint(x: 105, y: 15))
        let box = try mark(.box, from: CGPoint(x: 80, y: 55), to: CGPoint(x: 18, y: 38))
        let png = try await AnnotationFile(source).png([arrow, box])
        let image = try ImagePalette(preview: PinnedImage.preview(png))
        XCTAssertEqual(image.sample(.init(x: 30, y: 15))?.color, red)
        XCTAssertEqual(image.sample(.init(x: 18, y: 41))?.color, red)
        XCTAssertLessThan(try XCTUnwrap(image.sample(.init(x: 30, y: 42))).alpha, 150)
    }

    func testRotatedImageKeepsFullSizeAndOriginalFile() async throws {
        let url = try fixture(width: 3600, height: 1200, orientation: 6)
        let bytes = try Data(contentsOf: url)
        let file = AnnotationFile(try XCTUnwrap(PinnedImage(screenshot: url)))
        let preview = try await file.preview()
        XCTAssertEqual(preview.pixels, CGSize(width: 1200, height: 3600))
        XCTAssertLessThanOrEqual(preview.image.width * preview.image.height, PinnedImage.maxPixels)
        let mark = try XCTUnwrap(AnnotationMark(.cover, color: red, start: CGPoint(x: 20, y: 30),
                                                end: CGPoint(x: 50, y: 40), canvas: CGSize(width: 100, height: 300),
                                                pixels: preview.pixels))
        let output = url.deletingLastPathComponent().appendingPathComponent("标注.png")
        try await file.save([mark], to: output)
        let result = try ImageExport().raster(Data(contentsOf: output))
        XCTAssertEqual(result.width, 1200)
        XCTAssertEqual(result.height, 3600)
        let sample = try XCTUnwrap(result.cropping(to: CGRect(x: 298, y: 398, width: 4, height: 4)))
        let center = try ImagePalette(preview: PinnedImage.preview(XCTUnwrap(PinnedImage.png(sample))))
        XCTAssertEqual(center.sample(center.center)?.color, red)
        do {
            try await file.save([mark], to: url)
            XCTFail("禁止覆盖原图")
        } catch { }
        XCTAssertEqual(try Data(contentsOf: url), bytes)
        do {
            try await file.save([mark], to: output)
            XCTFail("禁止覆盖已有副本")
        } catch { }
    }

    func testModifiedImageAndMultipleFramesAreRejected() async throws {
        let url = try fixture()
        let file = AnnotationFile(try XCTUnwrap(PinnedImage(screenshot: url)))
        _ = try await file.preview()
        try Data(contentsOf: url).write(to: url, options: .atomic)
        let mark = try mark(.cover, from: .zero, to: CGPoint(x: 5, y: 6))
        do {
            _ = try await file.png([mark])
            XCTFail("导出前必须复核文件身份")
        } catch { XCTAssertEqual(error as? PinError, .file) }
        let multi = AnnotationFile(try XCTUnwrap(PinnedImage(screenshot: fixture(frames: 2))))
        do {
            _ = try await multi.preview()
            XCTFail("多页图片应在编辑前给出提示")
        } catch { XCTAssertEqual(error as? ImageExportError, .frames) }
    }
}
