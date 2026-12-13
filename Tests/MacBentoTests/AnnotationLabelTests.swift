/**
 * [INPUT]: 合成图片、模拟点按和撤销分支。AnnotationFile 在临时目录读取原图。
 * [OUTPUT]: 验证文字与序号的坐标、方向、对比色和序号连续性。
 * [POS]: 标注页离线回归。不打开窗口，不读取真实桌面或剪贴板。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics
import XCTest
@testable import MacBento

final class AnnotationLabelTests: XCTestCase {
    private let white = PixelColor(red: 255, green: 255, blue: 255)
    private let black = PixelColor(red: 0, green: 0, blue: 0)
    private let size = CGSize(width: 720, height: 480)

    func testTextAndStepAreDistinctClickTools() {
        let names = AnnotationMark.Tool.allCases.map(\.rawValue)
        XCTAssertTrue(names.contains("文字"))
        XCTAssertTrue(names.contains("序号"))
    }

    func testOnlyVisibleStepsAdvanceTheSequence() throws {
        let p = CGPoint(x: 80, y: 80)
        var history = AnnotationHistory()
        func step() throws -> AnnotationMark {
            try XCTUnwrap(AnnotationMark(.step, color: white, start: p, end: p,
                                         canvas: size, pixels: size, step: history.nextStep))
        }
        XCTAssertEqual(history.nextStep, 1)
        let first = try step()
        history.append(first)
        history.append(try XCTUnwrap(AnnotationMark(.text, color: white, start: p, end: p,
                                                    canvas: size, pixels: size, caption: "第二步")))
        history.append(try XCTUnwrap(AnnotationMark(.arrow, color: white, start: p, end: .zero,
                                                    canvas: size, pixels: size)))
        XCTAssertEqual(history.nextStep, 2)
        let second = try step()
        XCTAssertNotEqual(first, second)
        history.append(second)
        XCTAssertEqual(history.nextStep, 3)
        history.undo()
        XCTAssertEqual(history.nextStep, 2)
        history.redo()
        XCTAssertEqual(history.nextStep, 3)
        history.undo()
        let replacement = try step()
        XCTAssertEqual(second, replacement)
        history.append(replacement)
        XCTAssertFalse(history.canRedo)
    }

    func testInvalidLabelDoesNotCreateAMark() {
        for caption in ["", "　 ", "\n", "两\n行", String(repeating: "图", count: 81)] {
            XCTAssertNil(AnnotationMark(.text, color: white, start: .zero, end: .zero,
                                        canvas: size, pixels: size, caption: caption))
        }
        XCTAssertNil(AnnotationMark(.step, color: white, start: .zero, end: .zero,
                                    canvas: size, pixels: size, step: 0))
        XCTAssertNil(AnnotationMark(.step, color: white, start: CGPoint(x: -1, y: 1), end: .zero,
                                    canvas: size, pixels: size))
        XCTAssertNil(AnnotationMark(.text, color: white, start: .zero, end: CGPoint(x: CGFloat.nan, y: 1),
                                    canvas: size, pixels: size, caption: "图"))
    }

    private func render(_ marks: [AnnotationMark]) async throws -> ImagePalette {
        let context = try XCTUnwrap(CGContext(data: nil, width: Int(size.width), height: Int(size.height),
                                              bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let data = try XCTUnwrap(PinnedImage.png(XCTUnwrap(context.makeImage())))
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        try data.write(to: path, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: path) }
        let file = AnnotationFile(try XCTUnwrap(PinnedImage(screenshot: path)))
        let png = try await file.png(marks)
        return try ImagePalette(preview: PinnedImage.preview(png))
    }

    func testGlyphFacesUpOnScaledCanvasAndBothInkColorsContrast() async throws {
        let caption = try XCTUnwrap(AnnotationMark(.text, color: white, start: .zero,
                                                   end: CGPoint(x: 75, y: 50), canvas: CGSize(width: 360, height: 240),
                                                   pixels: size, caption: "L", labelSize: .large))
        let point = CGPoint(x: 320, y: 150)
        let number = try XCTUnwrap(AnnotationMark(.step, color: black, start: point, end: point,
                                                  canvas: size, pixels: size, step: 12, labelSize: .large))
        let image = try await render([caption, number])
        func count(_ ink: PixelColor, x: Int, rows: Range<Int>) -> Int {
            var total = 0
            for y in rows {
                for column in (x - 30)..<(x + 30) {
                    if let s = image.sample(.init(x: column, y: y)), s.alpha == 255, s.color == ink { total += 1 }
                }
            }
            return total
        }
        // 大写 L 的底横应在下半部。上下倒置或在整图底部绘制均不通过。
        let top = count(black, x: 150, rows: 70..<100)
        XCTAssertGreaterThan(top, 0)
        XCTAssertGreaterThan(count(black, x: 150, rows: 100..<130), top)
        XCTAssertGreaterThan(count(white, x: 320, rows: 120..<180), 0)
    }

    func testChineseLabelClampsToImageAndFitsLongText() async throws {
        let end = CGPoint(x: size.width + 90, y: size.height + 35)
        let title = try XCTUnwrap(AnnotationMark(.text, color: black, start: .zero, end: end,
                                                canvas: size, pixels: size, caption: "开启显示器同步"))
        let long = try XCTUnwrap(AnnotationMark(.text, color: white, start: .zero, end: .zero,
                                               canvas: size, pixels: size, caption: String(repeating: "开启", count: 40)))
        let image = try await render([title, long])
        XCTAssertEqual(image.image.width, 720)
        XCTAssertEqual(image.image.height, 480)
        XCTAssertEqual(image.sample(.init(x: 710, y: 470))?.alpha, 255)
        // ImagePalette 用 nil 表示全透明像素。
        XCTAssertNil(image.sample(.init(x: 360, y: 240)))
        for x in [8, 710] { XCTAssertEqual(image.sample(.init(x: x, y: 5))?.alpha, 255) }
        var visible = 0
        for x in 560..<720 {
            for y in 440..<480 {
                if image.sample(.init(x: x, y: y))?.color == white { visible += 1 }
            }
        }
        XCTAssertGreaterThan(visible, 0)
    }
}
