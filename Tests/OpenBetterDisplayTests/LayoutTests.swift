/**
 * [INPUT]: 用三块模拟屏和内存中的读写记录代替真实显示器。
 * [OUTPUT]: 验证布局计算、保护条件、试用回退和重连事件合并。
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

    @MainActor func testProtectionRequiresExactDeviceSet() throws {
        let preset = try XCTUnwrap(LayoutPreset(name: "办公室", draft: sample))
        var live = sample
        live.makeMain(2)
        let session = LayoutSession(backend: LayoutBackend(read: { live }, write: { _, _ in XCTFail("误写入") }))
        session.restoreIfNeeded()
        XCTAssertNil(session.protectedPreset)
        session.protect(preset)
        live.screens.removeLast()
        session.restoreIfNeeded()
        for uuid: String? in [nil, "屏幕2", "同型号替代屏"] {
            live.screens = Array(live.screens.prefix(2))
            live.screens.append(LayoutScreen(id: 3, uuid: uuid, name: "同型号", frame: sample.screens[2].frame))
            session.restoreIfNeeded()
        }
        XCTAssertNil(session.deadline)
        session.disableProtection()
    }

    @MainActor func testProtectionIgnoresMirrorOriginAndPendingEdits() throws {
        var configured = sample
        configured.mirror(3, from: 2)
        let preset = try XCTUnwrap(LayoutPreset(name: "演示", draft: configured))
        var live = configured
        live.screens[2].frame.origin = live.screens[1].frame.origin
        let session = LayoutSession(backend: LayoutBackend(read: { live }, write: { _, _ in XCTFail("误写入") }))
        session.protect(preset)
        session.restoreIfNeeded()
        session.refresh()
        session.draft.mirror(3, from: nil)
        live.makeMain(2)
        session.restoreIfNeeded()
        XCTAssertTrue(session.modified)
        XCTAssertNil(session.deadline)
        session.disableProtection()
    }

    @MainActor func testReconnectCoalescesEventsAndConfirmationKeepsProtection() async throws {
        let preset = try XCTUnwrap(LayoutPreset(name: "办公室", draft: sample))
        var live = sample
        live.makeMain(2)
        live.screens[0] = LayoutScreen(id: 101, uuid: "屏幕1", name: "重连", frame: live.screens[0].frame)
        var writes = [CGConfigureOption]()
        let session = LayoutSession(backend: LayoutBackend(read: { live }, write: { live = $0; writes.append($1) }))
        session.protect(preset)
        for _ in 0..<10 { session.scheduleProtection(after: .milliseconds(5)) }
        for _ in 0..<100 where session.deadline == nil { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(live.main, 101)
        XCTAssertTrue(session.automatic)
        session.restoreIfNeeded()
        XCTAssertEqual(writes, [.forAppOnly])
        session.finish(keep: true)
        session.restoreIfNeeded()
        XCTAssertEqual(writes, [.forAppOnly, .forSession])
        XCTAssertEqual(session.protectedPreset?.id, preset.id)
        XCTAssertFalse(session.automatic)
    }

    @MainActor func testProtectionTimeoutStopsRetryLoop() async throws {
        let preset = try XCTUnwrap(LayoutPreset(name: "办公室", draft: sample))
        var live = sample
        live.makeMain(2)
        var writes = [CGConfigureOption]()
        let session = LayoutSession(backend: LayoutBackend(read: { live }, write: { live = $0; writes.append($1) }))
        session.protect(preset)
        session.restoreIfNeeded(seconds: 0)
        XCTAssertEqual(live.main, 1)
        for _ in 0..<100 where session.deadline != nil { try await Task.sleep(for: .milliseconds(5)) }
        session.restoreIfNeeded()
        XCTAssertNil(session.protectedPreset)
        XCTAssertNil(session.deadline)
        XCTAssertEqual(live.main, 2)
        XCTAssertEqual(writes, [.forAppOnly, .forAppOnly])
    }

    @MainActor func testEmergencyDisableRestoresOnlyAutomaticPreview() throws {
        let preset = try XCTUnwrap(LayoutPreset(name: "办公室", draft: sample))
        var live = sample
        live.makeMain(2)
        let session = LayoutSession(backend: LayoutBackend(read: { live }, write: { draft, _ in live = draft }))
        session.protect(preset)
        session.restoreIfNeeded()
        session.disableProtection()
        XCTAssertEqual(live.main, 2)
        XCTAssertNil(session.protectedPreset)
        session.draft.makeMain(3)
        session.preview()
        session.protect(preset)
        session.disableProtection()
        XCTAssertEqual(live.main, 3)
        XCTAssertNotNil(session.deadline)
        session.finish(keep: false)
    }

    @MainActor func testAutomaticPreviewVerifiesSystemReadback() throws {
        let preset = try XCTUnwrap(LayoutPreset(name: "办公室", draft: sample))
        var live = sample
        live.makeMain(2)
        var writes = [CGConfigureOption]()
        let session = LayoutSession(backend: LayoutBackend(read: { live }, write: { _, scope in writes.append(scope) }))
        session.protect(preset)
        session.restoreIfNeeded()
        session.finish(keep: true)
        XCTAssertEqual(writes, [.forAppOnly])
        XCTAssertNotNil(session.message)
        session.disableProtection()
    }
}
