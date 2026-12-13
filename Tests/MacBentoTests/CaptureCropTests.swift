/**
 * [INPUT]: 合成的原图、缩放后的画布、连续编辑手势和临时文件。
 * [OUTPUT]: 验证裁剪工具、像素边界、撤销重做、标注对齐和 PNG 输出。
 * [POS]: 截图裁剪的离线测试。只读写合成图片，不访问屏幕或剪贴板。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics
import XCTest
@testable import MacBento

final class CaptureCropTests: XCTestCase {
    private let size = CGSize(width: 128, height: 80)
    private let red = PixelColor(red: 255, green: 0, blue: 0)
    private let green = PixelColor(red: 0, green: 255, blue: 0)

    private func crop(_ start: CGPoint, _ end: CGPoint, in area: CGRect? = nil,
                      canvas: CGSize? = nil) throws -> AnnotationMark {
        try XCTUnwrap(AnnotationMark(.crop, color: red, start: start, end: end, canvas: canvas ?? size,
                                     pixels: size, viewport: area))
    }

    func testCropIsAvailableInTheAnnotationToolbar() {
        XCTAssertTrue(AnnotationMark.Tool.allCases.map(\.rawValue).contains("裁剪"))
    }

    func testReversedCropUsesWholeSourcePixelsAndClampsThePointer() throws {
        let half = CGSize(width: 64, height: 40)
        let mark = try crop(CGPoint(x: 48.2, y: 29.7), CGPoint(x: -1, y: 2.8), canvas: half)
        XCTAssertEqual(mark.result, CGRect(x: 0, y: 5, width: 97, height: 55))
        let last = try crop(CGPoint(x: 63.5, y: 39.5), CGPoint(x: 88, y: 51), canvas: half)
        XCTAssertEqual(last.result, CGRect(x: 127, y: 79, width: 1, height: 1))
    }

    func testEmptyFullAndOutOfBoundsSelectionsHaveNoEffect() {
        for end in [CGPoint.zero, .init(x: 0, y: 4), .init(x: 70, y: 0), .init(x: 130, y: 82),
                    .init(x: 127.9, y: 79.9), .init(x: CGFloat.nan, y: 10)] {
            XCTAssertNil(AnnotationMark(.crop, color: red, start: .zero, end: end, canvas: size, pixels: size))
        }
        XCTAssertNil(AnnotationMark(.crop, color: red, start: .zero, end: CGPoint(x: 20, y: 30),
                                    canvas: size, pixels: size, viewport: CGRect(x: 100, y: 0, width: 64, height: 32)))
    }

    func testFractionalCanvasStillReachesLastRow() throws {
        let canvas = CGSize(width: 163.888, height: 102.43)
        let mark = try crop(CGPoint(x: 0, y: 1.6), CGPoint(x: 200, y: 150), canvas: canvas)
        XCTAssertEqual(mark.result, CGRect(x: 0, y: 1, width: 128, height: 79))
    }

    func testNestedCropUndoRedoAndBranchKeepTheExpectedBounds() throws {
        var history = AnnotationHistory()
        let first = try crop(CGPoint(x: 12, y: 8), CGPoint(x: 76, y: 48))
        history.append(first)
        let second = try crop(CGPoint(x: 12, y: 8), CGPoint(x: 76, y: 48), in: history.viewport)
        history.append(second)
        XCTAssertEqual(history.viewport, CGRect(x: 18, y: 12, width: 32, height: 20))
        history.undo()
        XCTAssertEqual(history.viewport, first.result)
        history.undo()
        XCTAssertNil(history.viewport)
        history.redo()
        history.redo()
        XCTAssertEqual(history.viewport, second.result)
        history.undo()
        history.append(try crop(.zero, CGPoint(x: 8, y: 8), in: history.viewport))
        XCTAssertEqual(history.viewport, CGRect(x: 12, y: 8, width: 4, height: 4))
        XCTAssertFalse(history.canRedo)
    }

    private func source() throws -> URL {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(data: nil, width: Int(size.width), height: Int(size.height),
                                              bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 0, green: 1, blue: 0, alpha: 1)
        context.fill(CGRect(x: 12, y: size.height - 9, width: 1, height: 1))
        let png = try XCTUnwrap(PinnedImage.png(XCTUnwrap(context.makeImage())))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        try png.write(to: url, options: .withoutOverwriting)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    func testCropAloneKeepsTheTopLeftPixelAndSourceFile() async throws {
        let url = try source()
        let original = try Data(contentsOf: url)
        let file = AnnotationFile(try XCTUnwrap(PinnedImage(screenshot: url)))
        let mark = try crop(CGPoint(x: 12, y: 8), CGPoint(x: 76, y: 48))
        let png = try await file.png([mark])
        let image = try ImagePalette(preview: PinnedImage.preview(png))
        XCTAssertEqual(image.image.width, 64)
        XCTAssertEqual(image.image.height, 40)
        XCTAssertEqual(image.sample(.init(x: 0, y: 0))?.color, green)
        XCTAssertNil(image.sample(.init(x: 0, y: 1)))
        XCTAssertEqual(try Data(contentsOf: url), original)
    }

    func testMarksBeforeAndAfterCropStayAlignedAtFullResolution() async throws {
        let file = AnnotationFile(try XCTUnwrap(PinnedImage(screenshot: source())))
        let before = try XCTUnwrap(AnnotationMark(.cover, color: red, start: CGPoint(x: 10, y: 9),
                                                  end: CGPoint(x: 17, y: 12), canvas: size, pixels: size))
        let area = try crop(CGPoint(x: 12, y: 8), CGPoint(x: 76, y: 48))
        let after = try XCTUnwrap(AnnotationMark(.cover, color: green, start: CGPoint(x: 10, y: 20),
                                                 end: CGPoint(x: 22, y: 32), canvas: size, pixels: size,
                                                 viewport: area.result))
        let png = try await file.png([before, area, after])
        let image = try ImagePalette(preview: PinnedImage.preview(png))
        XCTAssertEqual(image.sample(.init(x: 0, y: 1))?.color, red)
        XCTAssertEqual(image.sample(.init(x: 4, y: 3))?.color, red)
        XCTAssertNil(image.sample(.init(x: 5, y: 3)))
        XCTAssertEqual(image.sample(.init(x: 5, y: 10))?.color, green)
        XCTAssertEqual(image.sample(.init(x: 10, y: 15))?.color, green)
        XCTAssertNil(image.sample(.init(x: 11, y: 16)))
        do {
            _ = try await file.png([after])
            XCTFail("缺少上一步裁剪时禁止导出错误范围")
        } catch { XCTAssertEqual(error as? PinError, .file) }
    }

    func testNewLabelsFitWithinCroppedEdges() async throws {
        let file = AnnotationFile(try XCTUnwrap(PinnedImage(screenshot: source())))
        let area = try crop(CGPoint(x: 12, y: 8), CGPoint(x: 76, y: 48))
        let label = try XCTUnwrap(AnnotationMark(.text, color: red, start: .zero, end: .zero,
                                                 canvas: size, pixels: size, viewport: area.result,
                                                 caption: "整行显示"))
        let png = try await file.png([area, label])
        let image = try ImagePalette(preview: PinnedImage.preview(png))
        for x in [5, 58] { XCTAssertEqual(image.sample(.init(x: x, y: 3))?.alpha, 255) }
    }

    func testCroppedPreviewAndExportAgreeAtEveryPixel() async throws {
        let file = AnnotationFile(try XCTUnwrap(PinnedImage(screenshot: source())))
        let preview = try await file.preview()
        var history = AnnotationHistory()
        history.append(try crop(CGPoint(x: 4, y: 6), CGPoint(x: 68, y: 46)))
        history.append(try crop(CGPoint(x: 8, y: 2), CGPoint(x: 72, y: 42), in: history.viewport))
        history.append(try XCTUnwrap(AnnotationMark(.cover, color: red, start: CGPoint(x: 90, y: 20),
                                                    end: CGPoint(x: 126, y: 78), canvas: size, pixels: size,
                                                    viewport: history.viewport)))
        let area = try XCTUnwrap(history.viewport)
        let context = try XCTUnwrap(CGContext(data: nil, width: Int(area.width), height: Int(area.height),
                                              bitsPerComponent: 8, bytesPerRow: 0,
                                              space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        // SwiftUI 画布从左上角开始。离屏位图默认从左下角开始。
        context.translateBy(x: 0, y: area.height)
        context.scaleBy(x: 1, y: -1)
        history.drawPreview(preview, in: context, size: area.size)
        let visible = try ImagePalette(preview: XCTUnwrap(context.makeImage()))
        let png = try await file.png(history.marks)
        let saved = try ImagePalette(preview: PinnedImage.preview(png))
        XCTAssertEqual(saved.image.width, visible.image.width)
        XCTAssertEqual(saved.image.height, visible.image.height)
        for x in 0..<visible.image.width {
            for y in 0..<visible.image.height {
                let expected = saved.sample(.init(x: x, y: y))
                let actual = visible.sample(.init(x: x, y: y))
                XCTAssertEqual(actual?.color, expected?.color, "像素 (\(x), \(y))")
                XCTAssertEqual(actual?.alpha, expected?.alpha)
            }
        }
    }
}
