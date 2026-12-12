/**
 * [INPUT]: 用三块模拟屏和内存中的读写记录代替真实显示器。
 * [OUTPUT]: 验证吸附、镜像、主屏、预设和试用事务的回退路径。
 * [POS]: Layout 的离线回归测试，不调用系统配置接口。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import OpenBetterDisplay

final class LayoutTests: XCTestCase {
    private var sample: LayoutDraft {
        let screens = (1...3).map { index in
            LayoutScreen(id: UInt32(index), uuid: "屏幕\(index)", name: "同型号",
                         frame: CGRect(x: 1200 * (index - 1), y: 0, width: 1200, height: 800))
        }
        return LayoutDraft(screens: screens, main: 1)
    }

    func testSnapEdgesAndTranslateMain() {
        var draft = sample
        draft.move(3, to: CGPoint(x: 8, y: -815), tolerance: 20)
        XCTAssertEqual(draft.screens[2].frame.origin, CGPoint(x: 0, y: -800))
        draft.makeMain(3)
        XCTAssertEqual(draft.screens[2].frame.origin, .zero)
        XCTAssertEqual(draft.screens[0].frame.origin, CGPoint(x: 0, y: 800))
        XCTAssertEqual(draft.screens[1].frame.origin, CGPoint(x: 1200, y: 800))
        XCTAssertTrue(draft.isValid)
    }

    func testDraggedMainDoesNotOverlapNeighbors() {
        var draft = sample
        draft.move(1, to: CGPoint(x: 1320, y: 0), tolerance: 1)
        XCTAssertEqual(draft.screens[0].frame.origin, .zero)
        for screen in draft.screens.dropFirst() {
            XCTAssertTrue(screen.frame.intersection(draft.screens[0].frame).isEmpty)
        }
    }

    func testNoMirroredMainOrMirrorChain() {
        var draft = sample
        draft.mirror(1, from: 2)
        draft.mirror(3, from: 2)
        draft.mirror(2, from: 1)
        draft.makeMain(3)
        XCTAssertEqual(draft.main, 1)
        XCTAssertEqual(draft.desktops.map(\.id), [1, 2])
        draft.mirror(3, from: nil)
        XCTAssertEqual(draft.desktops.count, 3)
    }

    func testPresetUsesDeviceIdentityAfterReconnect() throws {
        var draft = sample
        draft.makeMain(2)
        draft.mirror(3, from: 2)
        let preset = try XCTUnwrap(LayoutPreset(name: "会议室", draft: draft))
        let encoded = try JSONEncoder().encode(preset)
        let decoded = try JSONDecoder().decode(LayoutPreset.self, from: encoded)
        var reconnected = sample
        reconnected.screens[1] = LayoutScreen(id: 19, uuid: "屏幕2", name: "新名称", frame: draft.screens[1].frame)
        reconnected.screens.reverse()
        let loaded = try XCTUnwrap(decoded.restoring(on: reconnected))
        XCTAssertEqual(loaded.main, 19)
        XCTAssertEqual(loaded.screens.first?.mirror, 19)
        reconnected.screens.removeLast()
        XCTAssertNil(decoded.restoring(on: reconnected))
    }

    @MainActor func testUnconfirmedChangesAutomaticallyRevert() async throws {
        let original = sample
        var live = original
        var writes = [CGConfigureOption]()
        let session = LayoutSession(backend: LayoutBackend(read: { live }, write: { live = $0; writes.append($1) }))
        session.refresh()
        session.draft.makeMain(2)
        session.preview(seconds: 0)
        XCTAssertEqual(live.main, 2)
        for _ in 0..<100 where session.deadline != nil { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertNil(session.deadline)
        XCTAssertEqual(live, original)
        XCTAssertEqual(writes, [.forAppOnly, .forAppOnly])
    }

    @MainActor func testOnlyConfirmationWritesSessionLayout() {
        var live = sample
        var writes = [CGConfigureOption]()
        let session = LayoutSession(backend: LayoutBackend(read: { live }, write: { live = $0; writes.append($1) }))
        session.refresh()
        session.draft.makeMain(2)
        session.preview()
        session.finish(keep: true)
        session.finish(keep: false)
        XCTAssertEqual(live.main, 2)
        XCTAssertEqual(writes, [.forAppOnly, .forSession])
        XCTAssertFalse(session.modified)
    }

    @MainActor func testHotPlugDiscardsStaleRollback() {
        var live = sample
        var writes = 0
        let session = LayoutSession(backend: LayoutBackend(read: { live }, write: { draft, _ in
            live = draft
            writes += 1
        }))
        session.refresh()
        session.draft.makeMain(2)
        session.preview()
        live.screens.removeLast()
        session.finish(keep: false)
        XCTAssertEqual(writes, 1)
        XCTAssertNil(session.deadline)
        XCTAssertNotNil(session.message)
    }
}
