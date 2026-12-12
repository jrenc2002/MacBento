/**
 * [INPUT]: 临时应用包、合成名称和单独的偏好域。
 * [OUTPUT]: 验证扫描边界、包标识去重、拼音搜索、选择移动和收藏恢复。
 * [POS]: 启动器离线测试。不读取本机应用列表，不向系统发出启动请求。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class LauncherTests: XCTestCase {
    private let suite = "MacBento.LauncherTests." + UUID().uuidString
    private var defaults: UserDefaults { UserDefaults(suiteName: suite)! }
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let editor = LauncherItem(id: "editor", name: "星河编辑器",
                                      url: URL(fileURLWithPath: "/sample/Nova Studio.app"), aliases: ["Éditeur"])

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: root)
    }

    private func bundle(_ path: String, _ id: String, type: String = "APPL") throws {
        let directory = root.appendingPathComponent(path).appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let info = ["CFBundleIdentifier": id, "CFBundlePackageType": type,
                    "CFBundleName": "Synthetic", "CFBundleExecutable": "Example"]
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try data.write(to: directory.appendingPathComponent("Info.plist"))
    }

    func testScanIsShallowAndDeduplicatesByBundleIdentity() async throws {
        try bundle("First/Sky.app", "org.example.sky")
        try bundle("First/Utilities/Stars.app", "org.example.stars")
        try bundle("Second/Sky Copy.app", "ORG.EXAMPLE.SKY")
        try bundle("Second/Sky.app", "org.example.another")
        try bundle("Second/Invalid.app", "org.example.invalid", type: "BNDL")
        try bundle("First/Other/Hidden.app", "org.example.hidden")
        try bundle("Second/.Invisible.app", "org.example.invisible")
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("Second/Alias.app"),
                                                  withDestinationURL: root.appendingPathComponent("First/Other/Hidden.app"))
        let roots = ["Missing", "First", "Second"].map { root.appendingPathComponent($0) }
        let scanned = await LauncherIndex.scan(roots: roots)
        XCTAssertEqual(scanned.count, 3)
        XCTAssertEqual(Set(scanned.map(\.id)), ["org.example.sky", "org.example.stars", "org.example.another"])
        XCTAssertTrue(scanned.first { $0.id == "org.example.sky" }?.url.path.hasSuffix("/First/Sky.app") == true)
        XCTAssertTrue(scanned.allSatisfy { $0.rank("synthetic") == 0 })
    }

    func testSearchUsesPinyinInitialsFilenameAndAliases() {
        var index = LauncherIndex(defaults: defaults)
        index.replace(with: [editor])
        for term in ["星河", "xinghe", "xīng hé", "XHBJQ", "星河 studio", "ＮＯＶＡ", "editeur", "ns"] {
            index.query = term
            XCTAssertEqual(index.selected?.id, editor.id, term)
        }
        index.query = "星河 未知"
        XCTAssertNil(index.selected)
    }

    func testExactBeforePrefixThenSubstringAndSelectionReset() {
        var index = LauncherIndex(defaults: defaults)
        let samples = ["Example Lab", "Laboratory", "Lab"].map {
            LauncherItem(id: $0, name: $0, url: root.appendingPathComponent($0 + ".app"))
        }
        index.replace(with: samples)
        index.query = "lab"
        XCTAssertEqual(index.results.map(\.name), ["Lab", "Laboratory", "Example Lab"])
        index.move(by: -1)
        XCTAssertEqual(index.selection, "Lab")
        index.move(by: 1)
        XCTAssertEqual(index.selection, "Laboratory")
        index.move(by: 1)
        index.move(by: 1)
        XCTAssertEqual(index.selection, "Example Lab")
        index.query = "oratory"
        XCTAssertEqual(index.selection, "Laboratory")
        index.replace(with: [])
        index.move(by: 1)
        XCTAssertNil(index.selection)
    }

    func testPersistOnlyFavoritesAndRestoreByIdentity() {
        var index = LauncherIndex(defaults: defaults)
        index.replace(with: [editor])
        index.toggleFavorite(editor.id, defaults: defaults)
        let stored = defaults.persistentDomain(forName: suite)
        XCTAssertEqual(stored?.count, 1)
        XCTAssertEqual(stored?["LauncherFavorites"] as? [String], [editor.id])
        var restored = LauncherIndex(defaults: defaults)
        restored.favoritesOnly = true
        XCTAssertTrue(restored.results.isEmpty)
        let moved = LauncherItem(id: editor.id, name: "新名称", url: root.appendingPathComponent("New.app"))
        restored.replace(with: [moved])
        XCTAssertEqual(restored.selected?.name, "新名称")
        restored.toggleFavorite(editor.id, defaults: defaults)
        XCTAssertTrue(restored.results.isEmpty)
        XCTAssertNil(restored.selection)
        restored.favoritesOnly = false
        XCTAssertEqual(restored.selection, editor.id)
    }
}
