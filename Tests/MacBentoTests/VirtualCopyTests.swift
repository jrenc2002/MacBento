/**
 * [INPUT]: 内存偏好、模拟连接和已保存的虚拟屏配置。
 * [OUTPUT]: 验证副本保留显示参数，分离序列号、名称与自动连接条件，确认前不写入。
 * [POS]: 虚拟屏复制入口的离线测试。通过同一份编辑草稿核对保存行为，不创建系统屏幕。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class VirtualCopyTests: XCTestCase {
    private final class MemoryDefaults: UserDefaults {
        var saved: Data?
        var writes = 0
        override func data(forKey key: String) -> Data? { saved }
        override func set(_ value: Any?, forKey key: String) {
            writes += 1
            saved = value as? Data
        }
    }

    private final class Connection: VirtualConnection {
        let displayID: UInt32 = 123
        @MainActor func start(_ profile: VirtualProfile, failure: @escaping @MainActor (String) -> Void) {}
    }

    @MainActor
    func testCopyKeepsModesAndSizeWithoutChangingLiveSourceOrPersistingBeforeSave() async {
        let defaults = MemoryDefaults()
        var requests: [UInt32] = []
        let store = VirtualStore(defaults: defaults) { profile in
            requests.append(profile.id)
            return Connection()
        }
        let source = VirtualProfile(
            id: 8, name: "竖屏", width: 1080, height: 1920, hiDPI: false,
            refreshRate: 59.94, restoreOnLaunch: true,
            customModes: [VirtualMode(width: 720, height: 1280, refreshRate: 90)],
            link: VirtualLink(members: ["A": "桌面"], requireAll: true),
            size: .pixelsPerInch(160), scaleRange: VirtualScaleRange(start: 70, end: 125, step: 4, unit: .multiple)
        )
        store.save(source, connectManually: true)
        let live = store.connections[source.id]
        XCTAssertNotNil(live)
        let draft = store.copyDraft(of: source)
        let copy = draft.preview
        XCTAssertEqual(store.profiles, [source])
        XCTAssertEqual(defaults.writes, 1)
        XCTAssertEqual(copy.name, "竖屏 副本")
        XCTAssertNotEqual(copy.id, source.id)
        XCTAssertNotEqual(copy.id, 0)
        XCTAssertFalse(copy.hiDPI)
        XCTAssertEqual(copy.size, source.size)
        XCTAssertEqual(copy.physicalSize?.millimeters, source.physicalSize?.millimeters)
        XCTAssertEqual(copy.scaleRange, source.scaleRange)
        XCTAssertEqual(copy.customModes, source.customModes)
        XCTAssertEqual(copy.modes, source.modes)
        XCTAssertEqual(copy.link, VirtualLink())
        XCTAssertFalse(copy.restoreOnLaunch)
        XCTAssertFalse(draft.connectByDefault)
        XCTAssertNil(draft.copyProblem(among: store.profiles))

        store.save(copy, connectManually: draft.connectByDefault)
        XCTAssertEqual(defaults.writes, 2)
        XCTAssertEqual(requests, [source.id])
        XCTAssertTrue(live === store.connections[source.id])
        XCTAssertNil(store.connections[copy.id])
        let restored = VirtualStore(defaults: defaults) { _ in Connection() }
        XCTAssertEqual(restored.profiles, [source, copy])
    }

    @MainActor
    func testCopyUsesFirstAvailableNameAndRechecksUserEdits() async {
        let store = VirtualStore(defaults: MemoryDefaults()) { _ in Connection() }
        let source = VirtualProfile(id: 1, name: "Studio", includeScaledModes: false, size: .inches(27))
        store.save(source)
        store.save(VirtualProfile(id: 2, name: " studio 副本 "))
        store.save(VirtualProfile(id: 3, name: "Studio 副本 2"))
        var draft = store.copyDraft(of: source)
        XCTAssertEqual(draft.preview.name, "Studio 副本 3")
        XCTAssertFalse(draft.preview.includeScaledModes)
        XCTAssertEqual(draft.preview.size, .inches(27))
        XCTAssertEqual(draft.preview.modes, [source.primary])
        XCTAssertFalse(store.profiles.contains { $0.id == draft.preview.id })
        draft.profile.name = " STUDIO "
        XCTAssertNotNil(draft.copyProblem(among: store.profiles))
        draft.profile.name = "其他"
        XCTAssertNil(draft.copyProblem(among: store.profiles))
        store.save(VirtualProfile(id: draft.id == 5 ? 6 : 5, name: "其他"))
        XCTAssertNotNil(draft.copyProblem(among: store.profiles))
    }

    func testCopyDetectsSerialClaimedDuringEditingAndAppliesLinksOnlyWhenChosen() {
        let source = VirtualProfile(id: 1, name: "演示")
        var draft = VirtualDraft(copying: source, id: 2, among: [source])
        let collision = VirtualProfile(id: 2, name: "外接")
        XCTAssertNotNil(draft.copyProblem(among: [source, collision]))
        XCTAssertNil(draft.copyProblem(among: [source]))
        draft.profile.link.members = ["A": "桌面"]
        XCTAssertTrue(draft.preview.link.configured)
        XCTAssertFalse(draft.connectByDefault)
        XCTAssertFalse(VirtualDraft(draft.preview).connectByDefault)
        XCTAssertFalse(source.link.configured)
    }

    @MainActor
    func testCopyDoesNotEnableStartupAndExistingEditorDefaultsAreUnchanged() async {
        let defaults = MemoryDefaults()
        let store = VirtualStore(defaults: defaults) { _ in Connection() }
        let source = store.draft()
        store.save(source)
        let copy = store.copyDraft(of: source)
        store.save(copy.preview, connectManually: copy.connectByDefault)
        XCTAssertFalse(VirtualStore.needsLaunch(in: defaults))
        XCTAssertTrue(store.connections.isEmpty)
        XCTAssertTrue(VirtualDraft(store.draft(), purpose: .create).connectByDefault)
        let edit = VirtualDraft(source)
        XCTAssertTrue(edit.connectByDefault)
        XCTAssertNil(edit.copyProblem(among: store.profiles))
    }
}
