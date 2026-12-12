/**
 * [INPUT]: 模拟桌面、内屏产品名词典、系统识别数据、镜像标志和布局坐标。
 * [OUTPUT]: 验证产品名与系统名称分开匹配。核对镜像组查询、坐标格式和只读约束。
 * [POS]: 命令行选屏回归。只用内存样本，不访问真实屏幕或显示通道。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics
import XCTest
@testable import MacBento

final class DisplaySelectionTests: XCTestCase {
    func testReadOnlyProductNameAndMirrorSyntax() {
        XCTAssertNotNil(CommandAction(["get", "-productName=Studio 27", "-name"]))
        XCTAssertNotNil(CommandAction(["get", "--productNameLike=studio", "-displayID"]))
        XCTAssertNotNil(CommandAction(["get", "-identifier=productName"]))
        XCTAssertNotNil(CommandAction(["get", "-name=Desk", "-placement", "-main", "-mirror"]))
    }

    func testReadOnlyFieldsPreserveOrderAndMainModeFastPath() throws {
        let query = try XCTUnwrap(DisplayRequest(["get", "-identifier=productName", "-placement", "-main", "-mirror"]))
        XCTAssertEqual(query.properties, [.productName, .placement, .main, .mirror])
        XCTAssertEqual(CommandAction(["--cli", "read", "main", "productName", "placement", "main", "mirror"]),
                       .request(query))
        XCTAssertEqual(CommandAction(["get", "-displayWithMainStatus", "-resolution", "-hiDPI"]),
                       .mainMode([.resolution, .hiDPI]))
        for args in [
            ["set", "-productName=Studio", "-brightness=0.4"],
            ["set", "-displayID=2", "-productNameLike=Studio", "-volume=10%"],
            ["set", "-name=Desk", "-mirror=on"],
            ["toggle", "-name=Desk", "-mirror"],
            ["get", "-productName=", "-name"],
            ["get", "-productNameLike=  ", "-name"],
            ["get", "-identifier=mirror"]
        ] {
            XCTAssertNil(CommandAction(args), args.joined(separator: " "))
        }
    }

    // MARK: - 合成 EDID 的显示名称描述符。行尾用换行和空格补齐 13 字节。
    private func edid(_ text: String, product: UInt8 = 77) -> Data {
        var bytes = [UInt8](repeating: 0, count: 128)
        bytes.replaceSubrange(0..<12, with: [0, 255, 255, 255, 255, 255, 255, 0, 6, 16, product, 0])
        bytes[57] = 0xfc
        let name = Array((text + "\n" + String(repeating: " ", count: 13)).utf8.prefix(13))
        bytes.replaceSubrange(59..<72, with: name)
        bytes[127] = 0 &- bytes.prefix(127).reduce(UInt8(0), &+)
        return Data(bytes)
    }

    @MainActor
    private func screen(_ id: UInt32, name: String, bytes: Data?) throws -> CommandDisplay {
        let mode = DisplayMode(width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, milliHz: 60_000)
        let desktop = DisplayInfo(id: id, uuid: "Screen-\(id)", name: name, builtIn: false, primary: id == 1,
                                  current: mode, modes: [mode])
        let device = CommandDisplay(desktop)
        device.hardware = try XCTUnwrap(MonitorIdentity(edid: edid("Example")))
        device.systemEDID = bytes
        return device
    }

    @MainActor
    func testProductNamesAreDistinctFromDesktopNamesAndIntersect() async throws {
        let first = try screen(1, name: "左侧屏幕", bytes: edid("Studio 27  "))
        let second = try screen(2, name: "右侧屏幕", bytes: edid("Studio 27"))
        let third = try screen(3, name: "Studio 27", bytes: nil)
        func ids(_ selectors: [String]) throws -> [UInt32] {
            let request = try XCTUnwrap(DisplayRequest(["get"] + selectors + ["-displayID"]))
            return try request.target.matching([first, second, third]).map { $0.endpoint.id }
        }
        XCTAssertEqual(try ids(["-name=Studio 27"]), [3])
        XCTAssertEqual(try ids(["-n=侧屏幕"]), [1, 2])
        XCTAssertEqual(try ids(["-productName=Studio 27"]), [1, 2])
        XCTAssertEqual(try ids(["--productNameLike=UDIO", "-displayWithNonMainStatus"]), [2])
        XCTAssertEqual(try ids(["-originalName=左侧屏幕", "-productName=Studio 27"]), [1])
        XCTAssertThrowsError(try ids(["-productName=studio 27"]))
        XCTAssertThrowsError(try ids(["-productNameLike=studio", "-displayID=3"]))
        let name = try await DisplayProperty.productName.read(first)
        XCTAssertEqual(name, "Studio 27")
    }

    @MainActor
    func testInvalidOrMissingProductNamesNeverUseDesktopName() async throws {
        var corrupt = edid("Studio")
        corrupt[127] ^= 1
        let cases: [Data?] = [nil, Data(), corrupt, edid("Studio", product: 78), edid("  "), edid("屏幕")]
        for bytes in cases {
            let device = try screen(1, name: "Studio", bytes: bytes)
            XCTAssertThrowsError(try DisplayTarget.productNameLike("studio").matching([device]))
            do {
                _ = try await DisplayProperty.productName.read(device)
                XCTFail("缺失的产品名不能借用桌面名称。")
            } catch let error as HardwareError {
                XCTAssertEqual(error, .unsupported)
            }
        }
    }

    func testPanelProductLabelIsStableAcrossSystemLanguages() {
        let translations = ["zh_CN": "彩色LCD", "en_GB": "Colour LCD", "en_US": "Color LCD"]
        XCTAssertEqual(AdvancedDisplayAPI.productLabel(translations), "Color LCD")
        XCTAssertEqual(AdvancedDisplayAPI.productLabel(["en-US": " Color LCD "]), "Color LCD")
        XCTAssertEqual(AdvancedDisplayAPI.productLabel(["zh_CN": "内屏", "zh_TW": "内屏"]), "内屏")
        XCTAssertEqual(AdvancedDisplayAPI.productLabel("Display"), "Display")
        XCTAssertNil(AdvancedDisplayAPI.productLabel(["fr": "A", "de": "B"]))
        XCTAssertNil(AdvancedDisplayAPI.productLabel(["en_US": "Panel\nOther"]))
        XCTAssertNil(AdvancedDisplayAPI.productLabel(["en": "  "]))
        XCTAssertNil(AdvancedDisplayAPI.productLabel(nil))
    }

    @MainActor
    func testMirrorSetMembershipAndSignedLogicalCoordinates() async throws {
        let display = try screen(2, name: "Desk", bytes: nil)
        display.bounds = CGRect(x: -1280, y: -30, width: 1280, height: 720)
        display.mirrorFlag = 1
        let placement = try await DisplayProperty.placement.read(display)
        let primary = try await DisplayProperty.main.read(display)
        let mirrored = try await DisplayProperty.mirror.read(display)
        XCTAssertEqual(placement, "-1280x-30")
        XCTAssertEqual(primary, "off")
        XCTAssertEqual(mirrored, "on")
        display.mirrorFlag = 0
        let independent = try await DisplayProperty.mirror.read(display)
        XCTAssertEqual(independent, "off")
    }

    @MainActor
    func testUnknownMirrorAndBoundsAreNotReportedAsOffOrZero() async throws {
        let display = try screen(1, name: "Desk", bytes: nil)
        func unavailable(_ key: DisplayProperty, _ expected: HardwareError) async throws {
            do {
                _ = try await key.read(display)
                XCTFail("无效读数不能作为有效状态返回。")
            } catch let error as HardwareError {
                XCTAssertEqual(error, expected)
            }
        }
        display.mirrorFlag = nil
        display.bounds = nil
        try await unavailable(.mirror, .noDevice)
        try await unavailable(.placement, .noDevice)
        display.mirrorFlag = Int(UInt32.max)
        try await unavailable(.mirror, .unsupported)
        for bounds in [CGRect.null, .zero, .infinite, CGRect(x: CGFloat.nan, y: 0, width: 1, height: 1)] {
            display.bounds = bounds
            try await unavailable(.placement, .unsupported)
        }
    }
}
