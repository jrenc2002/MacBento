/**
 * [INPUT]: 使用独立偏好域、合成屏幕身份、模拟权限与空白来源清单。
 * [OUTPUT]: 验证画中画方案只保留原屏与采集、画面参数，手动重开前后复核唯一身份。
 * [POS]: 离线验证停播后的重开。测试不读真实窗口，不创建采集，不显示浮窗。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class StreamSetupTests: XCTestCase {
    private let uuid = UUID().uuidString

    private func isolatedDefaults() throws -> UserDefaults {
        let suite = "MacBentoTests.StreamSetups." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return defaults
    }

    private func route(_ source: StreamSource = .screen(812341), target: CGDirectDisplayID? = nil,
                       fps: Int32 = 60, maxSide: Int = 2560, bind: Bool = true) throws -> StreamRoute {
        let request = try XCTUnwrap(StreamRequest(source: source, selection: [14], available: [14],
                                                 fps: fps, maxSide: maxSide, cursor: false))
        let owners: [CGWindowID: pid_t] = request.windows.isEmpty ? [:] : [14: 52]
        let bound = bind ? try XCTUnwrap(request.bound(display: uuid, owners: owners)) : request
        return StreamRoute(request: bound, target: target, title: "私密标题")
    }

    private func setup(_ name: String = "调色") throws -> StreamSetup {
        try StreamSetup(name: name, route: route(), style: StreamImage(zoom: 1.5, rotation: 90))
    }

    func testStoredSetupOmitsPrivateFieldsAndPreservesSeparatePicturePresets() throws {
        let defaults = try isolatedDefaults()
        let store = StreamSetupStore(defaults: defaults)
        let pictures = StreamPresetStore(defaults: defaults)
        let original = try StreamPreset(name: "调色", style: StreamImage())
        _ = try pictures.save(original)
        let route = try route()
        var image = StreamImage(zoom: 1.5, crop: StreamCrop(width: 0.8), flipX: true, rotation: 90)
        image.filters.enabled = true
        image.filters[.brightness] = 0.3
        image.color = .custom
        let record = try StreamSetup(name: " 调色 ", route: route, style: image)
        XCTAssertEqual(try store.save(record), [record])
        let saved = try XCTUnwrap(try StreamSetupStore(defaults: defaults).read().first)
        XCTAssertEqual(saved.name, original.name)
        XCTAssertEqual(saved, record)
        XCTAssertEqual(saved.picture, try StreamPreset(name: "调色", style: image))
        let data = try XCTUnwrap(defaults.data(forKey: StreamSetupStore.key))
        let raw = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(raw.contains(uuid))
        for field in [route.title, route.id.uuidString, "812341", "window", "path", "cube", "frame"] {
            XCTAssertFalse(raw.contains(field))
        }
        let other = try setup("调色")
        XCTAssertThrowsError(try store.save(other))
        XCTAssertEqual(try store.save(other, replacing: saved), [other])
        XCTAssertThrowsError(try store.remove(saved))
        XCTAssertTrue(try store.remove(other).isEmpty)
        XCTAssertNil(defaults.object(forKey: StreamSetupStore.key))
        XCTAssertEqual(try pictures.read(), [original])
    }

    func testOnlyBoundDisplayInFloatingWindowIsEligible() throws {
        let invalid = try [route(bind: false), route(.window(14), bind: false), route(.group(17)),
                           route(target: 31), route(fps: 0), route(fps: 45), route(maxSide: -1),
                           route(maxSide: 7681)]
        for route in invalid {
            XCTAssertThrowsError(try StreamSetup(name: "预览", route: route, style: StreamImage()))
        }
        XCTAssertNoThrow(try StreamSetup(name: "原生", route: route(maxSide: 0), style: StreamImage()))
    }

    func testResolutionRejectsAmbiguousOrUnavailableScreenAndAcceptsChangedNumber() throws {
        let record = try setup()
        func resolve(_ ids: [CGDirectDisplayID], available: Bool = true) -> StreamRequest? {
            record.request(screens: ids, identity: { $0 == 812341 ? UUID().uuidString : self.uuid },
                           available: { _ in available })
        }
        XCTAssertNil(resolve([]))
        XCTAssertNil(resolve([812341]))
        XCTAssertNil(resolve([14, 15]))
        XCTAssertNil(resolve([15], available: false))
        let request = try XCTUnwrap(resolve([812341, 15]))
        XCTAssertEqual(request, try route(.screen(15)).request)
        XCTAssertNil(request.bound(display: UUID().uuidString, owners: [:]))
    }

    func testInvalidStoredCaptureOptionsPreventReadOrOverwrite() throws {
        let defaults = try isolatedDefaults()
        let store = StreamSetupStore(defaults: defaults)
        let record = try setup()
        let data = try JSONEncoder().encode(record)
        let original = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let fields: [String: Any] = ["fps": 121, "maxSide": -1, "display": "broken"]
        for (key, value) in fields {
            var entry = original
            entry[key] = value
            let damaged = try JSONSerialization.data(withJSONObject: ["version": 1, "presets": [entry]])
            defaults.set(damaged, forKey: StreamSetupStore.key)
            XCTAssertThrowsError(try store.read())
            XCTAssertThrowsError(try store.save(record))
            XCTAssertEqual(defaults.data(forKey: StreamSetupStore.key), damaged)
        }
    }

    @MainActor
    func testEditorLoadsBeforePlaybackAndConfirmsReplacementForOriginalRouteOnly() throws {
        let defaults = try isolatedDefaults()
        let store = StreamSetupStore(defaults: defaults)
        let original = try setup()
        let replacement = try StreamSetup(name: original.name, route: route(), style: StreamImage())
        _ = try store.save(original)
        let editor = StreamRecordEditor(store: store)
        XCTAssertEqual(editor.records, [original])
        let output = UUID()
        editor.name = original.name
        editor.requestSave(output: output) { replacement }
        let pending = try XCTUnwrap(editor.pending)
        XCTAssertEqual(try store.read(), [original])
        editor.confirm(pending, isCurrent: { _ in false })
        XCTAssertEqual(try store.read(), [original])
        editor.confirm(pending, isCurrent: { $0 == output })
        XCTAssertEqual(try store.read(), [replacement])
        editor.confirm(.remove(original), isCurrent: { _ in true })
        XCTAssertNotNil(editor.warning)
        XCTAssertEqual(editor.records, [replacement])
        editor.confirm(.remove(replacement), isCurrent: { _ in false })
        XCTAssertTrue(editor.records.isEmpty)
    }

    @MainActor
    func testManualReopenChecksBeforeAndAfterReadingWithoutOverwritingDraft() async throws {
        let record = try setup()
        let request = try route(.screen(16)).request
        let session = StreamSession(routes: StreamRoutes())
        session.source = .window(2)
        session.target = 9
        session.style.rotation = 180
        let snapshot = StreamSession.SourceSnapshot(content: nil, items: [])
        var reads = 0
        var opens = 0
        func read() async -> StreamSession.SourceSnapshot {
            reads += 1
            XCTAssertTrue(session.busy)
            return snapshot
        }
        func start(_ selection: StreamRequest, _ style: StreamImage, _ result: StreamSession.SourceSnapshot) async {
            opens += 1
            XCTAssertEqual(selection, request)
            XCTAssertEqual(style.rotation, 90)
            XCTAssertEqual(style.zoom, 1.5)
            XCTAssertTrue(result === snapshot)
        }
        await session.reopen(record, allowed: { false }, resolve: { request }, read: read, start: start)
        XCTAssertTrue(session.needsPermission)
        await session.reopen(record, allowed: { true }, resolve: { nil }, read: read, start: start)
        XCTAssertEqual(reads, 0)
        await session.reopen(record, allowed: { true }, resolve: { reads == 0 ? request : nil }, read: read, start: start)
        XCTAssertNotNil(session.message)
        await session.reopen(record, allowed: { reads == 1 }, resolve: { request }, read: read, start: start)
        XCTAssertTrue(session.needsPermission)
        await session.reopen(record, allowed: { true }, resolve: { request }, read: {
            session.leaveSourcePanel()
            return snapshot
        }, start: start)
        XCTAssertEqual(opens, 0)
        session.source = .window(2)
        await session.reopen(record, allowed: { true }, resolve: { request }, read: read, start: start)
        XCTAssertEqual(opens, 1)
        XCTAssertNil(session.message)
        XCTAssertFalse(session.busy)
        XCTAssertEqual(session.source, .window(2))
        XCTAssertEqual(session.target, 9)
        XCTAssertEqual(session.style.rotation, 180)
        XCTAssertEqual(session.fps, 30)
        XCTAssertTrue(session.items.isEmpty)
    }
}
