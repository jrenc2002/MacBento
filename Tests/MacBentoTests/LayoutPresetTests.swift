/**
 * [INPUT]: 同型号屏幕、镜像与内存布局存档，不读真实屏幕或用户偏好。
 * [OUTPUT]: 验证方案重命名、缩略图与参照屏对齐只改草稿，不会绕过试用。
 * [POS]: 排列与镜像页的离线回归，复用 LayoutSession 的模拟设备入口。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class LayoutPresetTests: XCTestCase {
    private var sample: LayoutDraft {
        LayoutDraft(screens: [
            LayoutScreen(id: 1, uuid: "A", name: "屏幕", frame: CGRect(x: 0, y: 0, width: 1200, height: 800)),
            LayoutScreen(id: 2, uuid: "B", name: "屏幕", frame: CGRect(x: 1200, y: 0, width: 900, height: 600))
        ], main: 1)
    }

    func testMissingIdentityCannotBecomeAnAutomaticPreset() {
        var draft = sample
        draft.screens[1] = LayoutScreen(id: 2, uuid: "", name: "屏幕", frame: draft.screens[1].frame)
        XCTAssertNil(LayoutPreset(name: "不明屏幕", draft: draft))
    }

    func testTwelvePositionsUseOnlyTheSelectedReference() throws {
        let draft = sample
        let expected: [[CGPoint]] = [
            [0, 100, 200].map { CGPoint(x: -900, y: $0) },
            [0, 100, 200].map { CGPoint(x: 1200, y: $0) },
            [0, 150, 300].map { CGPoint(x: $0, y: -600) },
            [0, 150, 300].map { CGPoint(x: $0, y: 800) }
        ]
        let sides: [LayoutSide] = [.left, .right, .above, .below]
        for (index, side) in sides.enumerated() {
            let origins = try LayoutAnchor.allCases.map { anchor in
                let result = try XCTUnwrap(draft.aligned(2, nextTo: 1, side: side, anchor: anchor))
                XCTAssertEqual(result.main, 1)
                XCTAssertEqual(result.screens[0], draft.screens[0])
                return result.screens[1].frame.origin
            }
            XCTAssertEqual(origins, expected[index])
        }
        XCTAssertEqual(draft, sample)
    }

    func testMovingMainKeepsOriginAndRoundsOddCenters() throws {
        var draft = sample
        draft.screens[1].frame.size.width = 901
        let result = try XCTUnwrap(draft.aligned(1, nextTo: 2, side: .below, anchor: .center))
        XCTAssertEqual(result.screens[0].frame.origin, .zero)
        XCTAssertEqual(result.screens[1].frame.maxY, result.screens[0].frame.minY)
        XCTAssertEqual(result.screens[1].frame.midX, 600, accuracy: 0.5)
        XCTAssertTrue(result.isValid)
    }

    func testOccupiedPositionsAndMirrorTargetsCannotBeSelected() throws {
        var draft = sample
        draft.screens.append(LayoutScreen(id: 3, uuid: "C", name: "屏幕",
                                         frame: CGRect(x: -800, y: 0, width: 800, height: 900)))
        XCTAssertNil(draft.aligned(2, nextTo: 1, side: .left, anchor: .center))
        XCTAssertNil(draft.aligned(2, nextTo: 2, side: .above, anchor: .start))
        XCTAssertNil(draft.aligned(2, nextTo: 99, side: .above, anchor: .start))
        draft.mirror(3, from: 1)
        XCTAssertNil(draft.aligned(2, nextTo: 3, side: .above, anchor: .end))
        XCTAssertNil(draft.aligned(3, nextTo: 2, side: .above, anchor: .center))
        let result = try XCTUnwrap(draft.aligned(2, nextTo: 1, side: .left, anchor: .center))
        XCTAssertEqual(result.screens[2].mirror, 1)
    }

    func testReadAndRenamePreserveOriginalArchiveAndIdentity() throws {
        var draft = sample
        draft.makeMain(2)
        draft.mirror(1, from: 2)
        let one = try XCTUnwrap(LayoutPreset(name: "镜像", draft: draft))
        let two = try XCTUnwrap(LayoutPreset(name: "扩展", draft: sample))
        let data = try JSONEncoder().encode([one, two])
        let saved = try XCTUnwrap(LayoutPreset.decode(data))
        XCTAssertNil(LayoutPreset.Edit.rename(one, "   ").applying(to: saved))
        XCTAssertNil(LayoutPreset.Edit.rename(one, " 扩展 ").applying(to: saved))
        XCTAssertNil(LayoutPreset.Edit.add(two).applying(to: saved))
        let renamed = try XCTUnwrap(LayoutPreset.Edit.rename(one, " 演示 ").applying(to: saved))
        XCTAssertEqual(renamed.map(\.name), ["演示", "扩展"])
        XCTAssertEqual(renamed[0].id, one.id)
        let loaded = try XCTUnwrap(renamed[0].restoring(on: sample))
        XCTAssertEqual(loaded, one.restoring(on: sample))
        XCTAssertEqual(loaded.main, 2)
        XCTAssertEqual(loaded.screens[0].mirror, 2)
        XCTAssertEqual(loaded.screens[0].frame.origin, sample.screens[0].frame.origin)
        XCTAssertNil(LayoutPreset.Edit.remove(one).applying(to: renamed))
        XCTAssertNil(LayoutPreset.Edit.rename(one, "过期").applying(to: renamed))
        XCTAssertEqual(LayoutPreset.Edit.remove(renamed[0]).applying(to: renamed), [two])
        XCTAssertEqual(LayoutPreset.decode(data), [one, two])
    }

    func testDamagedDataNeverBecomesAnEmptyList() throws {
        let preset = try XCTUnwrap(LayoutPreset(name: "会议", draft: sample))
        XCTAssertEqual(LayoutPreset.decode(nil), [])
        XCTAssertNil(LayoutPreset.decode(Data()))
        XCTAssertNil(LayoutPreset.decode(Data("invalid".utf8)))
        XCTAssertNil(LayoutPreset.decode(try JSONEncoder().encode([preset, preset])))
    }

    @MainActor func testLoadAndRenameDoNotTriggerPreviewOrChangeProtection() throws {
        var live = sample
        var writes = 0
        let session = LayoutSession(backend: LayoutBackend(read: { live }, write: { after, _ in
            live = after
            writes += 1
        }))
        session.refresh()
        let target = try XCTUnwrap(live.aligned(2, nextTo: 1, side: .above, anchor: .center))
        let saved = try XCTUnwrap(LayoutPreset(name: "移动", draft: target))
        session.protect(saved)
        let rename = LayoutPreset.Edit.rename(saved, "悬挂")
        let changed = try XCTUnwrap(rename.applying(to: [saved]))
        session.updateProtection(afterEditing: changed)
        XCTAssertEqual(session.protectedPreset, changed[0])
        session.loadDraft(changed[0])
        XCTAssertEqual(session.draft, target)
        XCTAssertEqual(writes, 0)
        XCTAssertNil(session.deadline)
        session.preview()
        XCTAssertEqual(writes, 1)
        XCTAssertNil(session.protectedPreset)
        session.finish(keep: false)
        XCTAssertEqual(live, sample)
    }

    @MainActor func testDeletingProtectedRecordDisarmsAndMismatchedLoadKeepsDraft() throws {
        let saved = try XCTUnwrap(LayoutPreset(name: "双屏", draft: sample))
        var single = sample
        single.screens.removeLast()
        let session = LayoutSession(backend: LayoutBackend(read: { single }, write: { _, _ in XCTFail("误写入") }))
        session.refresh()
        session.protect(saved)
        session.updateProtection(afterEditing: [])
        XCTAssertNil(session.protectedPreset)
        session.loadDraft(saved)
        XCTAssertEqual(session.draft, single)
        XCTAssertNotNil(session.message)
    }
}
