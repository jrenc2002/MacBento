/**
 * [INPUT]: 使用合成 EDID、两路读取结果和自定义逻辑尺寸。
 * [OUTPUT]: 验证产品名边界、基本色度、CTA 格式、来源差异、校验失败和覆盖文件的编码。
 * [POS]: Diagnostics 的离线测试。无需真实显示器与写入权限。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class DiagnosticsTests: XCTestCase {
    private let target = DisplayOverride(vendor: 0x0610, product: 0x1234)

    private func checkedBlock(_ bytes: [UInt8]) -> Data {
        var block = bytes
        block[127] = 0 &- block.prefix(127).reduce(UInt8(0), &+)
        return Data(block)
    }

    private func fixture() -> Data {
        var base = [UInt8](repeating: 0, count: 128)
        base[0..<8] = [0, 255, 255, 255, 255, 255, 255, 0]
        base[8..<16] = [6, 16, 52, 18, 1, 2, 3, 4]
        base[16..<21] = [10, 31, 1, 4, 128]
        // 148.5 MHz，2200 × 1125 总时序。
        base[54..<62] = [2, 58, 128, 24, 113, 56, 45, 64]
        base[72..<77] = [0, 0, 0, 252, 0]
        base[77..<83] = ArraySlice("Panel\n".utf8)
        base[126] = 1
        var cta = [UInt8](repeating: 0, count: 128)
        cta[0..<8] = [2, 3, 8, 0, 0xe3, 6, 12, 1]
        return checkedBlock(base) + checkedBlock(cta)
    }

    func testProductNameNeverTruncatesIntoAnotherSelector() throws {
        func name(_ text: String) throws -> String? {
            var bytes = Array(fixture().prefix(128))
            bytes[77..<90] = ArraySlice((Array(text.utf8) + Array(repeating: UInt8(0), count: 13)).prefix(13))
            return try EDIDRecord(checkedBlock(bytes) + fixture().suffix(128)).name
        }
        XCTAssertNil(try name("Panel屏\n"))
        XCTAssertNil(try name("Panel\u{1}B"))
        XCTAssertEqual(try name("Panel\n  "), "Panel")
        XCTAssertEqual(try name("Panel"), "Panel")
        XCTAssertEqual(try name("0123456789ABC"), "0123456789ABC")
    }

    func testReadsNamesDimensionsAndHDR() throws {
        let bytes = fixture()
        let record = try EDIDRecord(bytes)
        XCTAssertEqual(record.data, bytes)
        XCTAssertEqual(record.manufacturer, "APP")
        XCTAssertEqual(record.name, "Panel")
        XCTAssertEqual(record.serial, 0x04030201)
        XCTAssertEqual(record.firstTiming, "1920 × 1080 · 60.00 Hz")
        XCTAssertEqual(record.hdrFormats, ["HLG", "PQ"])
        XCTAssertTrue(record.problems.isEmpty)
        XCTAssertEqual(record.hexDump.split(separator: "\n").count, 16)
    }

    func testRejectsIncompleteAndUnrecognizedInput() throws {
        XCTAssertThrowsError(try EDIDRecord(Data(count: 127)))
        XCTAssertThrowsError(try EDIDRecord(Data(count: 128)))
        XCTAssertThrowsError(try EDIDRecord(Data(count: EDIDRecord.maximumSize + 128)))
        XCTAssertFalse(try EDIDRecord(fixture().prefix(128)).problems.isEmpty)
    }

    func testBadChecksumKeepsBytesButPreventsOverride() throws {
        var bytes = fixture()
        bytes[10] ^= 1
        bytes[255] ^= 1
        let record = try EDIDRecord(bytes)
        XCTAssertEqual(record.problems.count, 2)
        XCTAssertEqual(record.data, bytes)
        XCTAssertThrowsError(try target.encode(record: record, sizes: [])) { error in
            XCTAssertEqual(error as? DisplayOverride.Issue, .invalidData)
        }
    }

    func testMalformedCTADataBlockDoesNotReadOutsideBoundary() throws {
        let bytes = fixture()
        var cta = Array(bytes.suffix(128))
        cta[4] = 0xff
        let record = try EDIDRecord(bytes.prefix(128) + checkedBlock(cta))
        XCTAssertTrue(record.hdrFormats.isEmpty)
        XCTAssertEqual(record.problems.count, 1)
    }

    func testOverridePreservesEDIDAndDoublesLogicalPixelsInBigEndian() throws {
        let record = try EDIDRecord(fixture())
        let size = try XCTUnwrap(DisplayOverride.Size(width: 1920, height: 1080))
        let xml = try target.encode(record: record, sizes: [size])
        let file = try PropertyListSerialization.propertyList(from: xml, format: nil)
        let values = try XCTUnwrap(file as? [String: Any])
        XCTAssertEqual(values["DisplayVendorID"] as? Int, 0x0610)
        XCTAssertEqual(values["DisplayProductID"] as? Int, 0x1234)
        XCTAssertEqual(values["IODisplayEDID"] as? Data, fixture())
        let expected = Data([0, 0, 15, 0, 0, 0, 8, 112, 0, 0, 0, 1, 0, 32, 0, 0])
        XCTAssertEqual(values["scale-resolutions"] as? [Data], [expected])
        let sizesOnly = try target.encode(record: nil, sizes: [size])
        let plist = try PropertyListSerialization.propertyList(from: sizesOnly, format: nil) as? [String: Any]
        XCTAssertNil(plist?["IODisplayEDID"])
    }

    func testRejectsWrongModelEmptyFileAndInvalidSizes() throws {
        let wrong = DisplayOverride(vendor: 0x0610, product: 1)
        XCTAssertThrowsError(try wrong.encode(record: EDIDRecord(fixture()), sizes: []))
        XCTAssertThrowsError(try target.encode(record: nil, sizes: []))
        XCTAssertNil(DisplayOverride.Size(width: 0, height: 1080))
        XCTAssertNil(DisplayOverride.Size(width: 1600, height: Int.max))
    }
    // MARK: - 设备声明与来源

    private func fixture(blocks: [UInt8], flags: UInt8 = 0) -> Data {
        var cta = [UInt8](repeating: 0, count: 128)
        cta[0..<4] = [2, 3, UInt8(blocks.count + 4), flags]
        cta.replaceSubrange(4..<(4 + blocks.count), with: blocks)
        return fixture().prefix(128) + checkedBlock(cta)
    }

    func testTenBitCoordinatesAndVersionedInterfaces() throws {
        var bytes = Array(fixture().prefix(128))
        bytes[20] = 0xb5
        bytes[23] = 120
        bytes[24] = 0x1c
        bytes[25..<35] = [0x6c, 0x0b, 128, 64, 32, 16, 8, 4, 80, 84]
        let record = try EDIDRecord(checkedBlock(bytes) + fixture().suffix(128))
        let values = Dictionary(uniqueKeysWithValues: record.details)
        XCTAssertEqual(values["声明接口"], "DisplayPort")
        XCTAssertEqual(values["每通道位深"], "10 位")
        XCTAssertEqual(values["默认伽马"], "2.20")
        XCTAssertEqual(values["红原色"], "x 0.5010 · y 0.2520")
        XCTAssertEqual(values["白点"], "x 0.3145 · y 0.3311")
        XCTAssertEqual(values["颜色格式"], "RGB 4:4:4、YCbCr 4:4:4、YCbCr 4:2:2")
        bytes[19] = 3
        bytes[23] = 255
        let old = try EDIDRecord(checkedBlock(bytes) + fixture().suffix(128))
        XCTAssertFalse(old.details.contains { ["声明接口", "每通道位深", "默认伽马", "颜色格式"].contains($0.0) })
    }

    func testAudioColorHDRLuminanceAndHDMI() throws {
        let bytes = fixture(blocks: [
            0x26, 0x09, 0x07, 0x05, 0x15, 0x04, 80,
            0xe3, 0x05, 0xc0, 0x80,
            0xe6, 0x06, 0x0c, 1, 128, 96, 255,
            0x67, 0x03, 0x0c, 0, 0x10, 0, 0x30, 60
        ], flags: 0x70)
        let record = try EDIDRecord(bytes)
        let values = record.details.map(\.1)
        XCTAssertTrue(record.problems.isEmpty)
        XCTAssertTrue(values.contains("LPCM · 最多 2 声道 · 32/44.1/48 kHz · 16/24 位"))
        XCTAssertTrue(values.contains("AC-3 · 最多 6 声道 · 48 kHz · 最高 640 kbps"))
        XCTAssertTrue(values.contains("BT.2020 YCC、BT.2020 RGB、ST 2113 RGB (P3)"))
        XCTAssertEqual(record.hdrFormats, ["HLG", "PQ"])
        XCTAssertTrue(values.contains("800.0 cd/m²"))
        XCTAssertTrue(values.contains("400.0 cd/m²"))
        XCTAssertTrue(values.contains("8.0000 cd/m²"))
        XCTAssertTrue(values.contains("HDMI"))
        XCTAssertTrue(values.contains("300 MHz"))
        XCTAssertTrue(values.contains("10 位、12 位"))
    }

    func testTruncatedBlocksAndUnspecifiedHDRLevels() throws {
        for bytes: [UInt8] in [[0x22, 9, 7], [0xe2, 6, 12], [0xe2, 5, 1], [0xe0]] {
            let record = try EDIDRecord(fixture(blocks: bytes))
            XCTAssertEqual(record.problems.count, 1)
            XCTAssertTrue(record.hdrFormats.isEmpty)
        }
        let zero = try EDIDRecord(fixture(blocks: [0xe6, 6, 4, 1, 0, 0, 255]))
        XCTAssertEqual(zero.hdrFormats, ["PQ"])
        XCTAssertFalse(zero.details.contains { $0.1.contains("cd/m²") })
    }

    func testCTASecondaryTimingAndLastByteBounds() throws {
        var cta = [UInt8](repeating: 0, count: 128)
        cta[0..<4] = [2, 3, 109, 0]
        cta[109..<117] = [2, 58, 128, 24, 113, 56, 45, 64]
        let bytes = fixture().prefix(128) + checkedBlock(cta)
        let record = try EDIDRecord(bytes)
        XCTAssertTrue(record.details.contains { $0.0 == "详细时序 2" && $0.1 == record.firstTiming })
        cta[2] = 127
        cta[109..<117] = ArraySlice(repeating: 0, count: 8)
        XCTAssertTrue(try XCTUnwrap(CTAExtension(cta)).descriptors.isEmpty)
        cta[2] = 128
        XCTAssertNil(CTAExtension(cta))
    }

    func testIndependentSourcesAndByteOffsets() throws {
        let original = fixture()
        let both = EDIDReadings(channel: .success(original), system: original)
        XCTAssertEqual(both.preferred, .channel)
        XCTAssertTrue(both.comparison?.contains("完全一致") == true)
        var changed = original
        changed[130] ^= 1
        let pair = EDIDReadings(channel: .success(changed), system: original)
        XCTAssertTrue(pair.comparison?.contains("0x0082") == true)
        XCTAssertEqual(try pair[.channel].get().data, changed)
        XCTAssertEqual(try pair[.system].get().data, original)
        let short = EDIDReadings(channel: .success(original), system: original.prefix(128))
        XCTAssertTrue(short.comparison?.contains("0x0080") == true)
        let unavailable = EDIDReadings(channel: .failure(EDIDRecord.Issue.invalidSize), system: original)
        XCTAssertNil(unavailable.comparison)
        XCTAssertEqual(unavailable.preferred, .system)
        XCTAssertThrowsError(try unavailable[.channel].get())
        XCTAssertEqual(try unavailable[.system].get().data, original)
    }
}
