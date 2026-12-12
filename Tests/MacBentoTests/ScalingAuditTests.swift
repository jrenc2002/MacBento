/**
 * [INPUT]: 合成型号、带摘要的内存文件、桌面模式与隔离的草稿偏好。
 * [OUTPUT]: 验证已安装尺寸核验、转向、未识别条目、刷新时保留草稿和撤销旧确认。
 * [POS]: Diagnostics 的只读核验测试。只生成内存内容，不访问实体屏、系统目录或授权命令。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class ScalingAuditTests: XCTestCase {
    private let model = DisplayOverride(vendor: 0x610, product: 0x31)
    private let small = DisplayOverride.Size(width: 1280, height: 720)!
    private let large = DisplayOverride.Size(width: 1920, height: 1080)!
    private let domain = "MacBento.ScalingAuditTests." + UUID().uuidString

    override func tearDown() {
        UserDefaults(suiteName: domain)?.removePersistentDomain(forName: domain)
    }

    private func state(_ entries: [Any], extra: [String: Any] = [:]) throws -> ScalingInstallation.State {
        var contents: [String: Any] = ["DisplayVendorID": model.vendor, "DisplayProductID": model.product]
        if !entries.isEmpty { contents["scale-resolutions"] = entries }
        contents.merge(extra) { _, value in value }
        let data = try PropertyListSerialization.data(fromPropertyList: contents, format: .xml, options: 0)
        return try ScalingInstallation(model: model).state(for: .init(sizes: [], data: data))
    }

    private func mode(_ size: DisplayOverride.Size, scale: Int, rotated: Bool = false) -> DisplayMode {
        let w = rotated ? size.height : size.width
        let h = rotated ? size.width : size.height
        return DisplayMode(width: w, height: h, pixelWidth: w * scale, pixelHeight: h * scale, milliHz: 60000)
    }

    private func audit(_ state: ScalingInstallation.State, modes: [DisplayMode] = [],
                       rotated: Bool = false) -> ScalingAudit? {
        ScalingAudit(model: model, state: state, modes: modes, rotated: rotated)
    }

    func testRequiresVerifiedMarkerAndSelectedModel() throws {
        XCTAssertNil(audit(.absent))
        XCTAssertNil(audit(.conflict))
        let xml = try model.encode(record: nil, sizes: [small])
        XCTAssertNil(audit(.managed(xml)))
        let active = try state([small.encoded(as: .highDensity)])
        guard case let .managed(bytes) = active else { return XCTFail("未生成测试配置") }
        XCTAssertNil(audit(.managed(bytes + Data([10]))))
        XCTAssertNil(ScalingAudit(model: .init(vendor: model.vendor, product: 42),
                                  state: active, modes: [], rotated: false))
    }

    func testCountsOnlyRequestedVariantsAndDeduplicatesRefreshRates() throws {
        let active = try state([large.encoded(as: .highDensity), small.encoded(as: .standard),
                                large.encoded(as: .standard), large.encoded(as: .highDensity)])
        let hi = mode(large, scale: 2)
        let fast = DisplayMode(width: hi.width, height: hi.height, pixelWidth: hi.pixelWidth,
                               pixelHeight: hi.pixelHeight, milliHz: 120000)
        let report = try XCTUnwrap(audit(active, modes: [hi, fast, mode(small, scale: 1), mode(small, scale: 2)]))
        XCTAssertEqual(report.rows.map(\.size), [small, large])
        XCTAssertNil(report.rows[0].high)
        XCTAssertEqual(report.rows[0].standard, true)
        XCTAssertEqual(report.rows[1].high, true)
        XCTAssertEqual(report.rows[1].standard, false)
        XCTAssertEqual(report.highCount, 1)
        XCTAssertEqual(report.standardCount, 1)
        XCTAssertEqual(report.missingCount, 1)
        XCTAssertEqual(report.unknownCount, 0)
    }

    func testUsesExactBackingPixelsAndRestoresPanelAxes() throws {
        let active = try state([large.encoded(as: .highDensity), large.encoded(as: .standard)])
        let mixed = DisplayMode(width: 1920, height: 1080, pixelWidth: 3840, pixelHeight: 1080, milliHz: 60000)
        let wrong = [mode(large, scale: 3), mixed, mode(large, scale: 2, rotated: true)]
        XCTAssertEqual(audit(active, modes: wrong)?.missingCount, 2)
        let portrait = [mode(large, scale: 2, rotated: true), mode(large, scale: 1, rotated: true)]
        let report = try XCTUnwrap(audit(active, modes: portrait, rotated: true))
        XCTAssertEqual(report.highCount, 1)
        XCTAssertEqual(report.standardCount, 1)
        XCTAssertEqual(report.missingCount, 0)
    }

    func testUnknownAndIncompleteEntriesStaySeparateFromMissingModes() throws {
        var odd = small.encoded(as: .highDensity)
        odd[3] |= 1
        var unsupported = small.encoded(as: .highDensity)
        unsupported[15] ^= 1
        let active = try state([small.encoded(as: .compatible), odd, Data(), unsupported, "未知", Data(count: 12)])
        let report = try XCTUnwrap(audit(active, modes: [mode(small, scale: 2)]))
        XCTAssertEqual(report.highCount, 1)
        XCTAssertEqual(report.unknownIndices, [2, 3, 4, 5, 6])
        XCTAssertEqual(report.unknownCount, 5)
        XCTAssertEqual(report.missingCount, 0)
        XCTAssertTrue(report.readOnly)
        XCTAssertTrue(try XCTUnwrap(audit(state([], extra: ["scale-resolutions": "非数组"]))).readOnly)
        XCTAssertTrue(try XCTUnwrap(audit(state([], extra: ["Other": 1]))).readOnly)
    }

    func testNameOnlyIsNotAMissingResolution() throws {
        let report = try XCTUnwrap(audit(state([], extra: ["DisplayProductName": "桌面"])))
        XCTAssertEqual(report.name, "桌面")
        XCTAssertTrue(report.rows.isEmpty)
        XCTAssertEqual(report.missingCount, 0)
        XCTAssertFalse(report.readOnly)
    }

    @MainActor func testReloadKeepsDraftAndInvalidatesOutdatedConfirmation() async throws {
        let target = ScalingTarget(model: model, native: nil, rotated: false, matchingNames: [])
        let shelf = ScalingDraft(target: target, defaults: UserDefaults(suiteName: domain)!)
        let installed = try state([large.encoded(as: .highDensity)])
        let editor = ScalingEditor(shelf: shelf, state: installed)
        XCTAssertNil(editor.result)
        XCTAssertEqual(editor.audit?.rows.map(\.size), [large])
        var draft = ScalingPlan()
        draft.custom = [.init(width: "1280", height: "720"), .init(width: "1280", height: "720")]
        editor.edit(draft)
        XCTAssertTrue(editor.result?.repeated.contains(small) == true)
        editor.confirm(removing: false)
        XCTAssertNotNil(editor.request)
        editor.refresh(state: installed, modes: [mode(large, scale: 2)])
        XCTAssertEqual(editor.audit?.highCount, 1)
        XCTAssertEqual(editor.audit?.rows.map(\.size), [large])
        XCTAssertEqual(editor.result?.sizes, [small])
        editor.refresh(state: .conflict, modes: [])
        XCTAssertNil(editor.request)
        XCTAssertNil(editor.audit)
        XCTAssertFalse(editor.canInstall)
        XCTAssertEqual(editor.plan, draft)
        XCTAssertEqual(shelf.restore(.conflict).draft, draft)
        editor.refresh(state: try state([Data([1])]), modes: [])
        XCTAssertFalse(editor.canInstall)
        editor.confirm(removing: true)
        XCTAssertNil(editor.request)
        editor.refresh(state: .absent, modes: [])
        XCTAssertTrue(editor.canInstall)
        XCTAssertEqual(editor.plan, draft)
    }
}
