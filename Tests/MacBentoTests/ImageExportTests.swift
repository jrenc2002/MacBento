/**
 * [INPUT]: CGContext 合成透明像素，Image I/O 写入方向、来源标记和多页 TIFF。文件用例各自创建临时目录。
 * [OUTPUT]: 离屏核对格式按钮宽度。验证像素预算、方向、透明度、原图元数据隔离、重名保护、失败字节统计和取消。
 * [POS]: Images 的离线回归。不打开选择器，不读取用户图片、桌面或剪贴板。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import MacBento

final class ImageExportTests: XCTestCase {
    @MainActor func testFormatPickerFitsEveryEncoderOnFirstAppearance() async throws {
        _ = NSApplication.shared
        let box = CGRect(x: 0, y: 0, width: 650, height: 555)
        let view = NSHostingView(rootView: ImageExportPanel().frame(width: box.width, height: box.height))
        let window = NSWindow(contentRect: box, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = view
        view.frame = box
        view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(150))
        view.layoutSubtreeIfNeeded()
        func picker(in parent: NSView) -> NSSegmentedControl? {
            if let control = parent as? NSSegmentedControl { return control }
            for child in parent.subviews {
                if let control = picker(in: child) { return control }
            }
            return nil
        }
        let control = try XCTUnwrap(picker(in: view))
        let formats = ImageExport.Format.available()
        XCTAssertEqual(control.segmentCount, formats.count)
        let font = control.font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let labels = formats.map { ($0.rawValue as NSString).size(withAttributes: [.font: font]).width }
        XCTAssertGreaterThanOrEqual(control.bounds.width, labels.reduce(0, +), "格式按钮被挤在一起")
        XCTAssertFalse(window.isVisible)
    }

    private func fixture(_ type: UTType = .png, frames: Int = 1, tags: [CFString: Any] = [:]) throws -> Data {
        let context = try XCTUnwrap(CGContext(data: nil, width: 256, height: 128, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.clear(CGRect(x: 0, y: 0, width: 256, height: 128))
        context.setFillColor(red: 0.1, green: 0.6, blue: 0.9, alpha: 0.8)
        context.fill(CGRect(x: 128, y: 0, width: 128, height: 128))
        let image = try XCTUnwrap(context.makeImage())
        let out = NSMutableData()
        let sink = try XCTUnwrap(CGImageDestinationCreateWithData(out, type.identifier as CFString, frames, nil))
        for _ in 0..<frames {
            CGImageDestinationAddImage(sink, image, tags as CFDictionary)
        }
        XCTAssertTrue(CGImageDestinationFinalize(sink))
        return out as Data
    }

    private func encoded(_ data: Data, options: ImageExport) throws -> Data {
        let out = NSMutableData()
        let consumer = try XCTUnwrap(CGDataConsumer(data: out as CFMutableData))
        try options.write(options.raster(data), to: consumer)
        return out as Data
    }

    private func temporaryFolder() throws -> URL {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: false)
        addTeardownBlock { try manager.removeItem(at: folder) }
        return folder
    }

    func testAvailableEncodersMatchImageIO() throws {
        let identifiers = try XCTUnwrap(CGImageDestinationCopyTypeIdentifiers() as? [String])
        let formats = ImageExport.Format.available()
        XCTAssertTrue(formats.contains(.png))
        XCTAssertTrue(formats.contains(.jpeg))
        XCTAssertEqual(formats.contains(.heic), identifiers.contains(UTType.heic.identifier))
        for format in formats {
            let bytes = try encoded(fixture(), options: ImageExport(format: format))
            let source = try XCTUnwrap(CGImageSourceCreateWithData(bytes as CFData, nil))
            XCTAssertEqual(CGImageSourceGetType(source) as String?, format.type.identifier)
            XCTAssertEqual(CGImageSourceGetCount(source), 1)
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
            XCTAssertEqual(image.width, 256)
            XCTAssertEqual(image.height, 128)
        }
    }

    func testRejectsOversizeAndInvalidSettingsBeforeDecoding() throws {
        var settings = ImageExport(longestSide: 320)
        XCTAssertEqual(try settings.limit(width: 6000, height: 6000), 320)
        XCTAssertEqual(try settings.limit(width: 64, height: 128), 128)
        XCTAssertThrowsError(try settings.limit(width: 6001, height: 6000))
        XCTAssertThrowsError(try settings.limit(width: Int.max, height: Int.max))
        XCTAssertThrowsError(try settings.limit(width: 0, height: 42))
        settings.longestSide = 0
        XCTAssertThrowsError(try settings.limit(width: 128, height: 256))
        settings.longestSide = nil
        settings.quality = .nan
        XCTAssertThrowsError(try settings.limit(width: 128, height: 256))
    }

    func testSinglePageOnlyAndNoUpscaling() throws {
        let settings = ImageExport(longestSide: 2048)
        let raster = try settings.raster(fixture(.tiff))
        XCTAssertEqual(raster.width, 256)
        XCTAssertEqual(raster.height, 128)
        XCTAssertEqual(raster.bitsPerComponent, 8)
        XCTAssertThrowsError(try settings.raster(fixture(.tiff, frames: 2))) {
            XCTAssertEqual($0 as? ImageExportError, .frames)
        }
        XCTAssertThrowsError(try settings.raster(fixture(.gif))) { XCTAssertEqual($0 as? PinError, .format) }
        XCTAssertThrowsError(try settings.raster(Data("not a photo".utf8)))
    }

    func testOrientationAppliedWithoutCopyingLocationOrCameraMetadata() throws {
        let data = try fixture(.jpeg, tags: [
            kCGImagePropertyOrientation: 6,
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFArtist: "PrivateArtist"],
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 30.1, kCGImagePropertyGPSLatitudeRef: "N",
                                            kCGImagePropertyGPSLongitude: 115.1, kCGImagePropertyGPSLongitudeRef: "E"],
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifLensModel: "PrivateLens"]
        ])
        XCTAssertNotNil(data.range(of: Data("PrivateArtist".utf8)))
        XCTAssertNotNil(data.range(of: Data("PrivateLens".utf8)))
        let input = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        let original = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(input, 0, nil) as? [CFString: Any])
        XCTAssertNotNil(original[kCGImagePropertyGPSDictionary])
        let bytes = try encoded(data, options: ImageExport(format: .jpeg, longestSide: 128))
        let source = try XCTUnwrap(CGImageSourceCreateWithData(bytes as CFData, nil))
        let info = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        XCTAssertEqual(info[kCGImagePropertyPixelWidth] as? Int, 64)
        XCTAssertEqual(info[kCGImagePropertyPixelHeight] as? Int, 128)
        XCTAssertEqual(info[kCGImagePropertyOrientation] as? Int ?? 1, 1)
        XCTAssertNil(info[kCGImagePropertyGPSDictionary])
        XCTAssertNil(bytes.range(of: Data("PrivateArtist".utf8)))
        XCTAssertNil(bytes.range(of: Data("PrivateLens".utf8)))
    }

    func testTransparencyIsPreservedOrFlattenedToWhite() throws {
        let data = try fixture()
        for format in ImageExport.Format.available() {
            let bytes = try encoded(data, options: ImageExport(format: format))
            let source = try XCTUnwrap(CGImageSourceCreateWithData(bytes as CFData, nil))
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
            let context = try XCTUnwrap(CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                                 bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setBlendMode(.copy)
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            let pixel = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
            for i in 0..<4 {
                if format == .png { XCTAssertEqual(pixel[i], 0) }
                else { XCTAssertGreaterThan(pixel[i], 245) }
            }
        }
    }

    @MainActor func testBatchSkipsFailuresAndNeverOverwritesAnExistingFile() async throws {
        let folder = try temporaryFolder()
        let first = folder.appendingPathComponent("示例.png")
        let second = folder.appendingPathComponent("示例.tiff")
        let sentinel = folder.appendingPathComponent("示例 2.png")
        let invalid = folder.appendingPathComponent("坏图.png")
        let bytes = try fixture()
        let more = try fixture(.tiff)
        let marker = Data("original".utf8)
        try bytes.write(to: first)
        try more.write(to: second)
        try marker.write(to: sentinel)
        try marker.write(to: invalid)
        var summary = ImageExportSummary()
        try await ImageExportBatch().run([first, invalid, second], into: folder, options: ImageExport(longestSide: 80)) {
            summary.record($0)
        }
        XCTAssertEqual(summary.saved, 2)
        XCTAssertEqual(summary.failed, 1)
        XCTAssertEqual(summary.before, Int64(bytes.count + more.count))
        XCTAssertEqual(try Data(contentsOf: first), bytes)
        XCTAssertEqual(try Data(contentsOf: sentinel), marker)
        let a = try Data(contentsOf: folder.appendingPathComponent("示例 3.png"))
        let b = try Data(contentsOf: folder.appendingPathComponent("示例 4.png"))
        XCTAssertEqual(summary.after, Int64(a.count + b.count))
        XCTAssertEqual(try ImageExport().raster(a).width, 80)
        XCTAssertEqual(try ImageExport().raster(b).height, 40)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 6)
    }

    @MainActor func testCancellationRetainsCompletedFilesOnly() async throws {
        let folder = try temporaryFolder()
        let file = folder.appendingPathComponent("test.png")
        try fixture().write(to: file)
        let job = Task {
            try await ImageExportBatch().run([file, file], into: folder, options: ImageExport()) { result in
                guard case .saved = result else { return XCTFail("未保存第一张图片") }
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        do {
            try await job.value
            XCTFail("未中止下一张")
        } catch is CancellationError {}
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted(), ["test 2.png", "test.png"])
    }

    @MainActor func testOnlyLocalFoldersAreAccepted() async throws {
        let directory = try temporaryFolder()
        let file = directory.appendingPathComponent("test.png")
        let remote = try XCTUnwrap(URL(string: "https://example.invalid/export"))
        try fixture().write(to: file)
        for folder in [file, remote] {
            do {
                try await ImageExportBatch().run([file], into: folder, options: ImageExport()) { _ in
                    XCTFail("不能向无效目录写入文件")
                }
                XCTFail("未拒绝导出目录")
            } catch {
                XCTAssertEqual(error as? ImageExportError, .folder)
            }
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["test.png"])
    }
}
