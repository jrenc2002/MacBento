/**
 * [INPUT]: 临时偏好域、模拟型号、缩放草稿与带校验标记的内存文件。
 * [OUTPUT]: 核对按型号恢复、确认快照、冲突下的导出、撤销基准和授权返回顺序。
 * [POS]: 覆盖面板与安装层的边界。不会读取或修改用户的显示偏好。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class ScalingDraftTests: XCTestCase {
    private let suite = "MacBento.ScalingTests." + UUID().uuidString
    private var defaults: UserDefaults { UserDefaults(suiteName: suite)! }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    private func store(_ product: UInt32 = 42) -> ScalingDraft {
        let target = ScalingTarget(model: .init(vendor: 0x610, product: product),
                                   native: .init(width: 3840, height: 2160), rotated: false, matchingNames: [])
        return ScalingDraft(target: target, defaults: defaults)
    }

    func testReadOnlyUntilEditingThenIsolateModels() {
        let initial = store().restore(.absent)
        XCTAssertEqual(initial.draft, initial.baseline)
        XCTAssertFalse(initial.draft.flexible)
        XCTAssertTrue(defaults.persistentDomain(forName: suite)?.isEmpty ?? true)
        var draft = initial.draft
        draft.custom = [.init(width: "1920")]
        store().save(draft)
        XCTAssertEqual(store().restore(.absent).draft, draft)
        XCTAssertTrue(store(43).restore(.absent).draft.custom.isEmpty)
        store().save(nil)
        let reset = store().restore(.absent)
        XCTAssertEqual(reset.draft, reset.baseline)
    }

    func testReceiptOnlyRestoresAnExactMatchAndPreservesLaterEdits() throws {
        let shelf = store()
        var sent = ScalingPlan()
        sent.flexible = true
        sent.name = "Desktop"
        let model = shelf.target.model
        let result = try sent.prepare(for: model, native: shelf.target.native)
        let installed = try ScalingInstallation(model: model).state(for: result)
        var later = sent
        later.name = "Current draft"
        shelf.save(later)
        shelf.recordApplied(sent)
        XCTAssertEqual(shelf.restore(installed).baseline, sent)
        XCTAssertEqual(shelf.restore(installed).draft, later)
        XCTAssertFalse(shelf.restore(.conflict).baseline.flexible)
        XCTAssertFalse(shelf.restore(.absent).baseline.flexible)
        shelf.recordApplied(later)
        XCTAssertFalse(shelf.restore(installed).baseline.flexible)
        shelf.recordApplied(nil)
        XCTAssertEqual(shelf.restore(.absent).draft, later)
    }

    @MainActor func testConfirmationSnapshotsOnlyCompleteEdits() async throws {
        let editor = ScalingEditor(shelf: store(), state: .absent)
        XCTAssertFalse(editor.canInstall)
        editor.editing.wrappedValue.flexible = true
        XCTAssertEqual(editor.result?.sizes.count, 81)
        editor.editing.wrappedValue.custom.append(.init(width: "1440"))
        XCTAssertFalse(editor.canInstall)
        editor.confirm(removing: false)
        XCTAssertNil(editor.request)
        editor.editing.wrappedValue.custom.removeAll()
        editor.confirm(removing: false)
        let request = try XCTUnwrap(editor.request)
        editor.editing.wrappedValue.step = 64
        XCTAssertEqual(editor.result?.sizes.count, 41)
        XCTAssertEqual(request.count, 81)
        XCTAssertEqual(request.plan?.step, 32)
        editor.request = nil
        editor.edit(nil)
        XCTAssertNil(editor.result)
        XCTAssertFalse(editor.canInstall)
    }

    @MainActor func testConflictAllowsPreviewOnlyAndMatchingFileAllowsRemoval() async throws {
        let shelf = store()
        var plan = ScalingPlan()
        plan.flexible = true
        shelf.save(plan)
        let locked = ScalingEditor(shelf: shelf, state: .conflict)
        let result = try XCTUnwrap(locked.result)
        for removal in [true, false] {
            locked.confirm(removing: removal)
            XCTAssertNil(locked.request)
        }
        let installed = try ScalingInstallation(model: shelf.target.model).state(for: result)
        shelf.recordApplied(plan)
        let editor = ScalingEditor(shelf: shelf, state: installed)
        XCTAssertFalse(editor.canInstall)
        editor.confirm(removing: true)
        XCTAssertNotNil(editor.request)
        XCTAssertNil(editor.request?.plan)
        editor.request = nil
        editor.editing.wrappedValue.name = "Changed"
        XCTAssertTrue(editor.canInstall)
        editor.edit(nil)
        XCTAssertFalse(editor.canInstall)
        XCTAssertEqual(editor.plan, plan)
    }
}
