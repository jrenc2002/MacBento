/**
 * [INPUT]: 使用独立临时目录、合成型号与实际生成的相对路径脚本。
 * [OUTPUT]: 仅编译授权脚本。验证首次创建、更新、撤销、并发变更、外部文件、校验和与符号链接。
 * [POS]: 只以普通账户在空目录运行。不会执行管理员授权、访问显示器或写入 /Library。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class ScalingInstallationTests: XCTestCase {
    private let model = DisplayOverride(vendor: 0x610, product: 0x3a)
    private var install: ScalingInstallation { .init(model: model) }
    private var folder: URL!
    private var file: URL {
        folder.appendingPathComponent("Displays/Contents/Resources/Overrides/DisplayVendorID-610/DisplayProductID-3a")
    }

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    private func sample(_ name: String = "Desk") throws -> ScalingPlan.Result {
        var plan = ScalingPlan()
        plan.flexible = true
        plan.name = name
        return try plan.prepare(for: model, native: .init(width: 3840, height: 2160))
    }

    private func run(_ change: ScalingInstallation.Change) throws -> Bool {
        guard !change.instructions.contains("/Library"), !change.instructions.contains("osascript") else {
            throw ScalingInstallation.Issue.invalid
        }
        let task = Process()
        task.currentDirectoryURL = folder
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", change.instructions]
        try task.run()
        task.waitUntilExit()
        return task.terminationStatus == 0
    }

    func testAuthorizationCompilesForLargestUpdateWithoutRunningIt() throws {
        var plan = ScalingPlan()
        plan.custom = (1...ScalingPlan.limit).map { .init(width: String(800 + $0), height: "600") }
        let first = try install.change(from: .absent, to: plan.prepare(for: model, native: nil))
        XCTAssertTrue(try run(first))
        let state = install.classify(try Data(contentsOf: file))
        plan.name = "Second"
        let update = try install.change(from: state, to: plan.prepare(for: model, native: nil))
        let source = folder.appendingPathComponent("request.applescript")
        try update.authorizationSource.write(to: source, atomically: true, encoding: .utf8)
        let compile = Process()
        compile.executableURL = URL(fileURLWithPath: "/usr/bin/osacompile")
        compile.arguments = ["-o", folder.appendingPathComponent("request.scpt").path, source.path]
        try compile.run()
        compile.waitUntilExit()
        XCTAssertEqual(compile.terminationStatus, 0)
    }

    func testCreatesUpdatesAndRemovesOnlyMatchingModel() throws {
        XCTAssertEqual(model.installURL.path,
                       "/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-610/DisplayProductID-3a")
        let first = try sample()
        let creation = try install.change(from: .absent, to: first)
        XCTAssertTrue(try run(creation))
        let old = try Data(contentsOf: file)
        let state = install.classify(old)
        XCTAssertEqual(state, .managed(old))
        XCTAssertThrowsError(try install.change(from: state, to: first))
        XCTAssertFalse(try run(creation))
        let new = try sample("屏幕 \"B\" & <A> ' $HOME")
        let update = try install.change(from: state, to: new)
        XCTAssertFalse(update.instructions.contains("$HOME"))
        XCTAssertTrue(try run(update))
        let updated = try Data(contentsOf: file)
        let plist = try PropertyListSerialization.propertyList(from: updated, format: nil) as? [String: Any]
        XCTAssertEqual(plist?["DisplayProductName"] as? String, "屏幕 \"B\" & <A> ' $HOME")
        XCTAssertFalse(try run(install.change(from: state, to: nil)))
        XCTAssertEqual(try Data(contentsOf: file), updated)
        XCTAssertTrue(try run(install.change(from: install.classify(updated), to: nil)))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testChangeDuringAuthorizationCannotOverwriteModifiedFile() throws {
        XCTAssertTrue(try run(install.change(from: .absent, to: sample())))
        let prior = install.classify(try Data(contentsOf: file))
        let change = try install.change(from: prior, to: sample("Changed"))
        let foreign = Data("other settings".utf8)
        try foreign.write(to: file)
        XCTAssertFalse(try run(change))
        XCTAssertEqual(try Data(contentsOf: file), foreign)
        XCTAssertThrowsError(try install.change(from: .conflict, to: nil))
        XCTAssertThrowsError(try install.change(from: .managed(foreign), to: nil))
    }

    func testRejectsSymbolicLinksAndAlternateFileNames() throws {
        let manager = FileManager.default
        let link = folder.appendingPathComponent("Displays")
        let neighbor = folder.appendingPathComponent("Other")
        try manager.createDirectory(at: neighbor, withIntermediateDirectories: false)
        try manager.createSymbolicLink(at: link, withDestinationURL: neighbor)
        let change = try install.change(from: .absent, to: sample())
        XCTAssertFalse(try run(change))
        XCTAssertEqual(try manager.contentsOfDirectory(atPath: neighbor.path), [])
        try manager.removeItem(at: link)
        try manager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try manager.createSymbolicLink(at: file, withDestinationURL: neighbor)
        XCTAssertFalse(try run(change))
        try manager.removeItem(at: file)
        try Data().write(to: file.appendingPathExtension("plist"))
        XCTAssertFalse(try run(change))
        XCTAssertFalse(manager.fileExists(atPath: file.path))
    }

    func testExternalOrChangedContentIsNotOwned() throws {
        let sample = try sample()
        XCTAssertEqual(install.classify(sample.data), .conflict)
        XCTAssertTrue(try run(install.change(from: .absent, to: sample)))
        let owned = try Data(contentsOf: file)
        XCTAssertEqual(install.classify(owned + Data([10])), .conflict)
        let other = ScalingInstallation(model: .init(vendor: model.vendor, product: 42))
        XCTAssertEqual(other.classify(owned), .conflict)
        XCTAssertThrowsError(try other.change(from: .absent, to: sample))
    }
}
