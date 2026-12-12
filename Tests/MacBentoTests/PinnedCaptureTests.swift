/**
 * [INPUT]: 合成图片、临时目录、模拟采集状态和离屏 AppKit 窗口。
 * [OUTPUT]: 验证截图来源、失效记录与文件替换、尺寸预算、方向、复制像素、窗口上限与取消。
 * [POS]: 仅测试图片置顶。不会截取桌面、显示窗口、访问真实图片或操作系统剪贴板。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import MacBento

final class PinnedCaptureTests: XCTestCase {
    private let still = CapturePlan(.captureArea, delay: 0, clipboard: false)

    private func image(_ width: Int = 32, _ height: Int = 16) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 0.1, green: 0.3, blue: 1, alpha: 0.8)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try XCTUnwrap(context.makeImage())
    }

    private func withFixture(_ operation: (URL, Data) throws -> Void) throws {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: folder) }
        let file = folder.appendingPathComponent("示例 截图.png")
        let bytes = try XCTUnwrap(PinnedImage.png(image()))
        try bytes.write(to: file)
        try operation(file, bytes)
    }

    @MainActor func testOnlySuccessfulScreenshotFilesCanBeRemembered() async throws {
        try withFixture { file, _ in
            for action in CaptureAction.allCases {
                for clipboard in [true, false] {
                    let plan = CapturePlan(action, delay: 0, clipboard: clipboard)
                    let expected = !clipboard && [.captureScreen, .captureArea, .captureWindow].contains(action)
                    let pins = PinnedCaptures()
                    pins.remember(file, plan: plan, exitCode: 1, cancelled: false)
                    XCTAssertFalse(pins.hasRecent)
                    pins.remember(file, plan: plan, exitCode: 0, cancelled: true)
                    XCTAssertFalse(pins.hasRecent)
                    pins.remember(file, plan: plan, exitCode: 0, cancelled: false)
                    XCTAssertEqual(pins.hasRecent, expected)
                }
            }
        }
    }

    func testReplacedAndLinkedScreenshotsDoNotFollowStalePath() throws {
        try withFixture { file, bytes in
            let source = try XCTUnwrap(PinnedImage(screenshot: file))
            XCTAssertEqual(try source.load().width, 32)
            try bytes.write(to: file, options: .atomic)
            XCTAssertThrowsError(try source.load())
            let link = file.appendingPathExtension("link")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
            XCTAssertNil(PinnedImage(screenshot: link))
            XCTAssertThrowsError(try PinnedImage(link).load())
            try FileManager.default.removeItem(at: file)
            XCTAssertThrowsError(try source.load())
        }
    }

    @MainActor func testMissingNewSuccessfulFileDoesNotLeaveOlderScreenshotSelected() async throws {
        let pins = PinnedCaptures()
        try withFixture { file, _ in
            pins.remember(file, plan: still, exitCode: 0, cancelled: false)
            XCTAssertTrue(pins.hasRecent)
            let missing = file.appendingPathExtension("missing")
            pins.remember(missing, plan: still, exitCode: 0, cancelled: false)
            XCTAssertFalse(pins.hasRecent)
        }
    }

    func testLargeScreenshotIsIdentifiedButNeverDecoded() throws {
        try withFixture { file, _ in
            let handle = try FileHandle(forWritingTo: file)
            try handle.truncate(atOffset: UInt64(PinnedImage.maxBytes + 1))
            try handle.close()
            let source = try XCTUnwrap(PinnedImage(screenshot: file))
            XCTAssertThrowsError(try source.load()) { XCTAssertEqual($0 as? PinError, .size) }
        }
    }

    func testNonLocalAddressesAndUnsupportedContentAreRejected() throws {
        for path in ["https://example.invalid/screen.png", "file://example.invalid/screen.png"] {
            let url = try XCTUnwrap(URL(string: path))
            XCTAssertThrowsError(try PinnedImage(url).load())
            XCTAssertNil(PinnedImage(screenshot: url))
        }
        XCTAssertThrowsError(try PinnedImage.preview(Data("not a PNG".utf8)))
        let data = NSMutableData()
        let sink = try XCTUnwrap(CGImageDestinationCreateWithData(
            data as CFMutableData, UTType.gif.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(sink, try image(), nil)
        XCTAssertTrue(CGImageDestinationFinalize(sink))
        XCTAssertThrowsError(try PinnedImage.preview(data as Data))
    }

    func testPreviewBudgetAppliesBeforeAndAfterDecode() throws {
        XCTAssertThrowsError(try PinnedImage.edge(width: 0, height: 10))
        XCTAssertThrowsError(try PinnedImage.edge(width: Int.max, height: Int.max))
        XCTAssertThrowsError(try PinnedImage.edge(width: 6001, height: 6000))
        XCTAssertEqual(try PinnedImage.edge(width: 32, height: 16), 32)
        XCTAssertEqual(try PinnedImage.edge(width: 7680, height: 100), PinnedImage.maxEdge)
        XCTAssertLessThan(try PinnedImage.edge(width: 6000, height: 6000), PinnedImage.maxEdge)
        let encoded = try XCTUnwrap(PinnedImage.png(image(2450, 1100)))
        let result = try PinnedImage.preview(encoded)
        XCTAssertLessThanOrEqual(result.width, PinnedImage.maxEdge)
        XCTAssertLessThanOrEqual(result.width * result.height, PinnedImage.maxPixels)
        XCTAssertEqual(result.bitsPerPixel, 32)
        XCTAssertEqual(Double(result.width) / Double(result.height), 2450.0 / 1100, accuracy: 0.01)
    }

    func testOrientedImageCopiesPreviewPixelsWithoutOriginalMetadata() throws {
        let data = NSMutableData()
        let sink = try XCTUnwrap(CGImageDestinationCreateWithData(
            data as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil))
        let tags: [CFString: Any] = [kCGImagePropertyOrientation: 6,
                                    kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFArtist: "PrivateSample"]]
        CGImageDestinationAddImage(sink, try image(), tags as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(sink))
        let preview = try PinnedImage.preview(data as Data)
        XCTAssertEqual(preview.width, 16)
        XCTAssertEqual(preview.height, 32)
        let copy = try XCTUnwrap(PinnedImage.png(preview))
        XCTAssertNil(copy.range(of: Data("PrivateSample".utf8)))
        XCTAssertEqual(try PinnedImage.preview(copy).height, 32)
    }

    @MainActor func testPanelCapacityClosingAndContentRelease() async throws {
        _ = NSApplication.shared
        let pins = PinnedCaptures()
        let pixel = try image()
        let first = try XCTUnwrap(pins.attach(pixel))
        XCTAssertFalse(first.isVisible)
        XCTAssertEqual(first.level, .floating)
        XCTAssertFalse(first.hidesOnDeactivate)
        XCTAssertFalse(first.isRestorable)
        XCTAssertNotNil(first.contentView)
        for _ in 1..<PinnedCaptures.capacity { XCTAssertNotNil(pins.attach(pixel)) }
        XCTAssertNil(pins.attach(pixel))
        XCTAssertFalse(pins.canPin)
        first.close()
        XCTAssertNil(first.contentView)
        XCTAssertTrue(pins.canPin)
        XCTAssertNotNil(pins.attach(pixel))
        pins.closeAll()
        XCTAssertEqual(pins.count, 0)
        XCTAssertFalse(pins.hasPins)
    }

    @MainActor func testCloseAllDiscardsPendingRequestAndPreservesRecentScreenshot() async throws {
        _ = NSApplication.shared
        let pins = PinnedCaptures()
        try withFixture { file, _ in
            pins.remember(file, plan: still, exitCode: 0, cancelled: false)
            pins.remember(file, plan: still, exitCode: 1, cancelled: false)
            XCTAssertTrue(pins.hasRecent)
            pins.pinRecent()
            XCTAssertTrue(pins.loading)
            XCTAssertFalse(pins.canPin)
            pins.closeAll()
            XCTAssertFalse(pins.loading)
        }
        await Task.yield()
        XCTAssertFalse(pins.hasPins)
    }
}
