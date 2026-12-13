/**
 * [INPUT]: 模拟内外屏档位、渲染编码与重连。设 MACBENTO_TEST_MAIN_BPC 时另读主屏当前模式。
 * [OUTPUT]: 验证同类多选、跨类交集、未知值、同尺寸冲突与刷新时的身份核对。
 * [POS]: 模式浏览器单元测试和可选的主屏只读验证。不会切换模式。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
import IOKit.graphics
@testable import MacBento

final class ModeInspectionTests: XCTestCase {
    private let safe = UInt32(kDisplayModeValidFlag | kDisplayModeSafeFlag)
    private let standard = UInt32(kDisplayModeDefaultFlag)
    private let native = UInt32(kDisplayModeNativeFlag)

    private func mode(_ width: Int, _ height: Int, _ rate: Int) -> DisplayMode {
        .init(width: width, height: height, pixelWidth: width * 2, pixelHeight: height * 2, milliHz: rate)
    }

    @MainActor
    func testCurrentMainModeMatchesIndependentlyVerifiedChannelDepth() throws {
        let reference = ProcessInfo.processInfo.environment["MACBENTO_TEST_MAIN_BPC"]
        try XCTSkipIf(reference == nil, "须先独立核实本机主屏的每通道渲染位数")
        let bits = try XCTUnwrap(reference.flatMap(Int.init))
        let panel = try XCTUnwrap(DisplayCatalog.screens().first(where: \.primary))
        let current = try XCTUnwrap(ModeInspection.read(panel)[panel.current])
        XCTAssertEqual(current.depth, bits)
    }

    func testEncodingReportsPerChannelOnlyForKnownFormats() {
        for (encoding, bits) in [(IO16BitDirectPixels, 5), (IO32BitDirectPixels, 8),
                                 (kIO30BitDirectPixels, 10), (kIO64BitDirectPixels, 16),
                                 (kIO16BitFloatPixels, 16), (kIO32BitFloatPixels, 32)] {
            XCTAssertEqual(ModeInspection(flags: safe, encoding: encoding).depth, bits)
        }
        for encoding in [nil, "", "unknown", IOYUV422Pixels, IO8BitIndexedPixels] {
            XCTAssertNil(ModeInspection(flags: safe, encoding: encoding).depth)
        }
    }

    func testModeRecordRequiresMatchingDepthAndRGBInSameReport() {
        let ten = "    BitsPerSample = 10;\n"
        let rgb = "    PixelEncoding = \"\(kIO30BitDirectPixels)\";\n"
        let eight = "\tBitsPerSample = 8;\n"
        let byte = "PixelEncoding = \"\(IO32BitDirectPixels)\";\n"
        for (report, bits) in [(ten + rgb, 10), (byte + eight, 8)] {
            let item = ModeInspection(flags: native | safe, report: "Mode [{\n" + report + "}]")
            XCTAssertEqual(item.depth, bits)
            XCTAssertTrue(item.isNative)
        }
        for report in ["", ten, rgb, eight + rgb, ten + byte, ten + rgb + byte, ten + rgb + ten,
                       "TotalBitsPerSample = 10;\n" + rgb, "BitsPerSample = 1.0;\n" + rgb,
                       ten + "PixelEncoding = unknown;\n", ten + String(rgb.dropLast(2))] {
            let item = ModeInspection(flags: standard, report: report)
            XCTAssertNil(item.depth)
            XCTAssertTrue(item.isDefault)
        }
    }

    func testDuplicateGeometryCannotInventDepthOrSafety() {
        var item = ModeInspection(flags: safe | native | standard, encoding: IO32BitDirectPixels)
        XCTAssertTrue(item.isNative && item.isDefault)
        XCTAssertFalse(item.hasWarning)
        item.merge(.init(flags: safe | standard, encoding: kIO30BitDirectPixels))
        XCTAssertNil(item.depth)
        XCTAssertFalse(item.isNative)
        XCTAssertTrue(item.isDefault)
        XCTAssertTrue(item.ambiguous)
        item.merge(.init(flags: UInt32(kDisplayModeValidFlag), encoding: IO32BitDirectPixels))
        XCTAssertTrue(item.hasWarning)
        XCTAssertNil(item.depth)
        XCTAssertFalse(item.isDefault)
        XCTAssertTrue(ModeInspection(flags: 0, encoding: nil).hasWarning)
        XCTAssertTrue(ModeInspection(flags: UInt32(kDisplayModeSafeFlag), encoding: nil).hasWarning)
    }

    func testMultipleSelectionsIntersectAcrossGroupsWithoutLosingAutomaticRates() {
        let hd = mode(1920, 1080, 59_940), equal = mode(1920, 1080, 60_000)
        let wide = mode(1440, 900, 0), square = mode(900, 900, 0)
        let modes = [hd, equal, wide, square]
        let records = [
            hd: ModeInspection(flags: safe | standard, encoding: kIO30BitDirectPixels),
            equal: ModeInspection(flags: safe, encoding: IO32BitDirectPixels),
            wide: ModeInspection(flags: safe | native, encoding: IO32BitDirectPixels)
        ]
        var filter = ModeFilter()
        func found() -> [DisplayMode] {
            filter.results(in: modes, favorites: [wide.id], inspections: records)
        }
        XCTAssertEqual(found(), modes)
        filter.rates = [59_940, 0]
        XCTAssertEqual(found(), [hd, wide, square])
        filter.aspects = ["16:9", "16:10"]
        XCTAssertEqual(found(), [hd, wide])
        filter.depths = [10]
        XCTAssertEqual(found(), [hd])
        filter.depths.insert(8)
        XCTAssertEqual(found(), [hd, wide])
        filter.favoritesOnly = true
        XCTAssertEqual(found(), [wide])
        filter.configured = [hd]
        XCTAssertTrue(found().isEmpty)
        filter = ModeFilter()
        filter.depths = [8, 10]
        XCTAssertEqual(found(), [hd, equal, wide])
        XCTAssertTrue(filter.results(in: modes, favorites: []).isEmpty)
    }

    func testSearchPreservesMatchesAcrossRepeatedAndAutomaticRates() {
        let compact = mode(1280, 720, 59_940)
        let wide = mode(1440, 900, 59_940)
        let flexible = mode(1440, 900, 0)
        let modes = [wide, flexible, compact]
        let hz = compact.rate.lowercased().replacingOccurrences(of: " ", with: "")
        let cases = [
            (hz, [wide, compact]), ("16:9 " + hz, [compact]), ("自动", [flexible]),
            ("2560 * 1440  HiDPI", [compact]), ("1280X720", [compact]),
            ("1440\tx 900 16:10", [wide, flexible]), ("1440x900", [wide, flexible]),
            ("200％ 16:9", [compact]), ("1920×1080", [])
        ]
        for (text, expected) in cases {
            XCTAssertEqual(ModeFilter(query: text).results(in: modes, favorites: [], nativeWidth: 2560),
                           expected, text)
        }
    }

    func testInspectionChecksIdentityBeforeAndAfterReading() {
        let original = mode(1920, 1080, 60_000)
        let panel = DisplayInfo(id: 5, uuid: "same", name: "test", builtIn: false, primary: true,
                                current: original, modes: [original])
        var identity = "different"
        var reads = 0
        func inspect() -> [DisplayMode: ModeInspection] {
            ModeInspection.read(panel, identity: { _ in identity }, fetch: { _ in
                reads += 1
                if reads == 1 { identity = "other" }
                return [(original, ModeInspection(flags: self.safe, encoding: IO32BitDirectPixels)),
                        (original, ModeInspection(flags: self.safe, encoding: kIO30BitDirectPixels))]
            })
        }
        XCTAssertTrue(inspect().isEmpty)
        XCTAssertEqual(reads, 0)
        identity = "same"
        XCTAssertTrue(inspect().isEmpty)
        identity = "same"
        let records = inspect()
        XCTAssertEqual(records.count, 1)
        XCTAssertTrue(records[original]?.ambiguous == true)
        XCTAssertNil(records[original]?.depth)
    }
}
