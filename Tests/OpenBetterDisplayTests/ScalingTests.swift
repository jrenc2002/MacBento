/**
 * [INPUT]: 合成面板尺寸、文本边界、当前模式和型号编号。
 * [OUTPUT]: 核对范围交集、异常数值、模式去重、转屏状态与两种密度的大端编码。
 * [POS]: 独立验证缩放预览与型号配置，不读取硬件或写入系统目录。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import OpenBetterDisplay

final class ScalingTests: XCTestCase {
    let model = DisplayOverride(vendor: 0x610, product: 0x3a)
    let native = DisplayOverride.Size(width: 3840, height: 2160)

    func testBoundsIntersectWithoutChangingWidthStep() throws {
        var plan = ScalingPlan()
        plan.flexible = true
        plan.minimum = .init(width: "1280", height: "743")
        plan.maximum = .init(width: "2560", height: "799")
        plan.step = 32
        let result = try plan.prepare(for: model, native: native)
        XCTAssertEqual(result.sizes.map(\.width), [1344, 1376, 1408])
        XCTAssertEqual(result.sizes.map(\.height), [756, 774, 792])
        plan.minimum.height = "0"
        plan.maximum.width = ""
        XCTAssertEqual(try plan.prepare(for: model, native: native).sizes.first?.width, 1280)
    }

    func testPanelBasisAndInactiveBounds() throws {
        var plan = ScalingPlan()
        plan.flexible = true
        XCTAssertThrowsError(try plan.prepare(for: model, native: nil))
        plan.panel = .init(width: "1200", height: "1920")
        plan.minimum.width = "800"
        let sizes = try plan.prepare(for: model, native: nil).sizes
        XCTAssertEqual(sizes.first?.height, 1280)
        plan.minimum.width = "-1"
        XCTAssertThrowsError(try plan.prepare(for: model, native: native))
        plan.flexible = false
        plan.custom = [.init(width: "768", height: "1024")]
        XCTAssertEqual(try plan.prepare(for: model, native: native).sizes.count, 1)
    }

    func testNumericLimitsAndImpossibleShape() {
        var plan = ScalingPlan()
        plan.flexible = true
        for upper in ["1280", "1281", "900000000", String(Int.max)] {
            plan.maximum.width = upper
            XCTAssertThrowsError(try plan.prepare(for: model, native: native))
        }
        plan.maximum = .init(width: "1500", height: "500")
        XCTAssertThrowsError(try plan.prepare(for: model, native: native))
        plan.flexible = false
        plan.custom = [.init(width: "3000000000", height: "900")]
        XCTAssertThrowsError(try plan.prepare(for: model, native: native))
        plan.custom = [.init(width: "900", height: String(repeating: "7", count: 32))]
        XCTAssertThrowsError(try plan.prepare(for: model, native: native))
    }

    func testCustomRowsAndRequestedFlags() throws {
        var plan = ScalingPlan()
        plan.name = "  My Panel  "
        let size = ScalingPlan.Row(width: "1280", height: "720")
        plan.custom = [size, size, .init(), .init(width: "0", height: "720")]
        func plist() throws -> [String: Any] {
            let result = try plan.prepare(for: model, native: native)
            XCTAssertEqual(result.sizes.count, 1)
            return try XCTUnwrap(PropertyListSerialization.propertyList(from: result.data, format: nil) as? [String: Any])
        }
        let hi = Data([0,0,10,0, 0,0,5,160, 0,0,0,9, 0,160,0,0])
        let standard = Data([0,0,5,0, 0,0,2,208, 0,0,0,1])
        let dict = try plist()
        XCTAssertEqual(dict["DisplayProductName"] as? String, "My Panel")
        XCTAssertEqual(dict["scale-resolutions"] as? [Data], [hi, standard])
        XCTAssertNil(dict["IODisplayEDID"])
        plan.includeStandard = false
        XCTAssertEqual(try plist()["scale-resolutions"] as? [Data], [hi])
        plan.name = "bad\u{00}name"
        XCTAssertThrowsError(try plan.prepare(for: model, native: native))
    }

    func testCurrentModesAreIndependentFromRequests() throws {
        let size = try XCTUnwrap(DisplayOverride.Size(width: 1920, height: 1080))
        let hi = DisplayMode(width: 1080, height: 1920, pixelWidth: 2160, pixelHeight: 3840, milliHz: 60000)
        let lo = DisplayMode(width: 1080, height: 1920, pixelWidth: 1080, pixelHeight: 1920, milliHz: 60000)
        XCTAssertEqual(ScalingAvailability(modes: [hi], rotated: false).status(size), "尚未提供")
        XCTAssertEqual(ScalingAvailability(modes: [hi], rotated: true).status(size), "HiDPI")
        XCTAssertEqual(ScalingAvailability(modes: [lo, hi], rotated: true).status(size), "HiDPI 和标准")
    }
}
