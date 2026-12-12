/**
 * [INPUT]: 使用合成 EDID、错误扩展块与自定义逻辑尺寸。
 * [OUTPUT]: 验证识别数据、错误提示和覆盖文件的编码。
 * [POS]: Diagnostics 的离线测试。无需真实显示器与写入权限。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import OpenBetterDisplay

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
}
