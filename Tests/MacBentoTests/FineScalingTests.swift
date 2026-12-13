/**
 * [INPUT]: 合成面板、比例步长、旧草稿、命令参数和可用模式。所有配置文件都在内存构建。
 * [OUTPUT]: 验证按界面放大率生成的等比例桌面、像素步长、编码、旋转、筛选边界与成本上限。
 * [POS]: Diagnostics 的缩放生成回归。只比较请求与模拟读数，不对主机应用任何配置。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class FineScalingTests: XCTestCase {
    let model = DisplayOverride(vendor: 0x610, product: 0x38)
    let native = DisplayOverride.Size(width: 3840, height: 2160)!

    private func plan(_ step: Int?) throws -> ScalingPlan {
        var original = ScalingPlan()
        original.flexible = true
        let serialized = try JSONEncoder().encode(original)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: serialized) as? [String: Any])
        object["magnificationStep"] = step
        return try JSONDecoder().decode(ScalingPlan.self, from: JSONSerialization.data(withJSONObject: object))
    }

    func testOnePercentContainsEveryWholeMagnificationAndHalfNative() throws {
        let config = try plan(1)
        let result = try config.prepare(for: model, native: native)
        let expected = (100...300).reversed().map { Int((384000.0 / Double($0)).rounded()) }
        XCTAssertEqual(result.sizes.count, 201)
        XCTAssertTrue(result.sizes.map(\.width) == expected)
        XCTAssertTrue(result.sizes.contains(.init(width: 1920, height: 1080)!))
        XCTAssertTrue(result.sizes.contains(.init(width: 3072, height: 1728)!))
        let file = try ScalingInstallation(model: model).state(for: result)
        let rotated = DisplayMode(width: 1728, height: 3072, pixelWidth: 3456, pixelHeight: 6144, milliHz: 60000)
        let audit = try XCTUnwrap(ScalingAudit(model: model, state: file, modes: [rotated], rotated: true))
        XCTAssertEqual(audit.highCount, 1)
        XCTAssertEqual(audit.standardCount, 0)
        XCTAssertEqual(audit.rows.count, 201)
        XCTAssertFalse(audit.readOnly)
    }

    func testHeightBoundsAndCustomEntriesDoNotShiftPercentages() throws {
        var config = try plan(5)
        config.minimum.height = "1080"
        config.maximum = .init(width: "3220", height: "1728")
        config.custom = [.init(width: "3072", height: "1728"), .init(width: "2561", height: "1441")]
        let result = try config.prepare(for: model, native: native)
        XCTAssertEqual(result.repeated, [.init(width: 3072, height: 1728)!])
        XCTAssertEqual(result.sizes.count, 17)
        XCTAssertEqual(result.sizes.first?.width, 1920)
        XCTAssertEqual(result.sizes.last?.width, 3072)
        XCTAssertTrue(result.sizes.contains(.init(width: 2561, height: 1441)!))
    }

    func testRoundTripNewAndLegacyPixelDrafts() throws {
        var old = try plan(nil)
        XCTAssertEqual(try old.prepare(for: model, native: native).sizes.count, 81)
        old.step = 1
        old.minimum.width = "1900"
        old.maximum.width = "1940"
        XCTAssertEqual(try old.prepare(for: model, native: native).sizes.map(\.width), Array(1900...1940))
        var new = try plan(2)
        new.panel = .init(width: "1440", height: "2560")
        let restored = try JSONDecoder().decode(ScalingPlan.self, from: JSONEncoder().encode(new))
        let result = try restored.prepare(for: model, native: nil)
        XCTAssertEqual(result.sizes.count, 101)
        XCTAssertTrue(result.sizes.contains(.init(width: 720, height: 1280)!))
        XCTAssertEqual(result.sizes.first?.height, 853)
    }

    func testCommandMatchesPanelIncludingSinglePixelAndRejectsTwoSteps() throws {
        let target = ScalingTarget(model: model, native: native, rotated: false, matchingNames: [])
        func xml(_ json: String) throws -> Data {
            try ScalingCommand.export(Data(json.utf8), for: target)
        }
        let viaPanel = try plan(1).prepare(for: model, native: native)
        XCTAssertEqual(try xml(#"{"flexible":true,"magnificationStep":1}"#), viaPanel.data)
        var pixels = try plan(nil)
        pixels.step = 1
        pixels.minimum = .init(width: "1920", height: "1080")
        pixels.maximum = .init(width: "1930", height: "1086")
        XCTAssertEqual(try xml(#"{"flexible":true,"step":1,"minimum":"1920x1080","maximum":"1930x1086"}"#),
                       try pixels.prepare(for: model, native: native).data)
        for json in [
            #"{"flexible":true,"magnificationStep":1,"step":32}"#,
            #"{"flexible":false,"magnificationStep":2,"name":"A"}"#,
            #"{"flexible":true,"magnificationStep":3}"#,
            #"{"flexible":true,"magnificationStep":"1"}"#
        ] { XCTAssertThrowsError(try xml(json)) }
    }

    func testSmallPanelsCollapseDuplicateWidthsWithoutLosingEndpoints() throws {
        let result = try plan(1).prepare(for: model, native: .init(width: 90, height: 60))
        XCTAssertEqual(result.sizes.map(\.width), Array(30...90))
        XCTAssertTrue(result.repeated.isEmpty)
    }

    func testUntrustedLimitsAndVeryLargePercentagesStayBounded() throws {
        for step in [0, -1, 3, Int.max] {
            let config = try plan(step)
            XCTAssertThrowsError(try config.prepare(for: model, native: native))
        }
        var config = try plan(1)
        config.minimum.width = "1"
        XCTAssertThrowsError(try config.prepare(for: model, native: native)) {
            XCTAssertEqual($0 as? ScalingPlan.Issue, .tooMany)
        }
        config.maximum.width = "4"
        let giant = DisplayOverride.Size(width: 2147483647, height: 2147483647)
        XCTAssertEqual(try config.prepare(for: model, native: giant).sizes.map(\.width), [1, 2, 3, 4])
    }
}
