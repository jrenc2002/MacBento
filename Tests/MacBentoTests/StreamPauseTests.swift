/**
 * [INPUT]: 传入模拟设备身份、窗口所属进程、独立离屏窗口和内存色块。
 * [OUTPUT]: 验证暂停时逐路保留画面、最后一路释放采集，继续时拒绝越权与来源误配。
 * [POS]: 串流生命周期的离线测试。不枚举真实来源，不申请权限或启动录屏。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import CoreImage
import Metal
import XCTest
@testable import MacBento

final class StreamPauseTests: XCTestCase {
    private func request(_ source: StreamSource = .window(15), windows: Set<CGWindowID> = []) throws -> StreamRequest {
        try XCTUnwrap(StreamRequest(source: source, selection: windows, available: windows,
                                    fps: 30, maxSide: 1920, cursor: true))
    }

    func testPauseAndRemovalReleaseOnlyTheLastLiveOutput() throws {
        let input = try request()
        let first = StreamRoute(request: input, target: nil, title: "画中画")
        let second = StreamRoute(request: input, target: 3, title: "全屏")
        var routes = StreamRoutes()
        routes.add(first)
        routes.add(second)
        XCTAssertNil(routes.pause(first.id))
        XCTAssertEqual(routes.outputs(for: input).map(\.id), [second.id])
        XCTAssertEqual(routes.pause(second.id), input)
        XCTAssertNil(routes.pause(second.id))
        XCTAssertTrue(routes.outputs(for: input).isEmpty)
        XCTAssertEqual(routes.entries.map(\.id), [first.id, second.id])
        routes.resume(first.id)
        XCTAssertEqual(routes.outputs(for: input).map(\.id), [first.id])
        XCTAssertEqual(routes.remove(first.id), input)
        XCTAssertNil(routes.remove(second.id))
        routes.resume(second.id)
        XCTAssertTrue(routes.entries.isEmpty)
    }

    func testReacquisitionRejectsChangedSourceIdentities() throws {
        let group = try request(.group(3), windows: [12, 15])
        let owners: [CGWindowID: pid_t] = [12: 51, 15: 52]
        let bound = try XCTUnwrap(group.bound(display: "A", owners: owners))
        XCTAssertEqual(bound.bound(display: "A", owners: owners), bound)
        XCTAssertNil(bound.bound(display: "B", owners: owners))
        XCTAssertNil(bound.bound(display: nil, owners: owners))
        XCTAssertNil(bound.bound(display: "A", owners: [12: 51]))
        XCTAssertNil(bound.bound(display: "A", owners: [12: 51, 15: 53]))
        XCTAssertNil(bound.bound(display: "A", owners: [12: 51, 15: 52, 16: 52]))
        let screen = try XCTUnwrap(request(.screen(7)).bound(display: "C", owners: [:]))
        XCTAssertNil(screen.bound(display: "A", owners: [:]))
        let window = try XCTUnwrap(request().bound(display: nil, owners: [15: 52]))
        XCTAssertNil(window.bound(display: nil, owners: [15: 9]))
        XCTAssertNil(window.bound(display: nil, owners: [:]))
        XCTAssertNotEqual(window, try request().bound(display: nil, owners: [15: 9]))
    }

    @MainActor
    func testPauseDetachesBufferWithoutLosingStyleOrControls() throws {
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "需要 Metal 离屏绘图。")
        _ = NSApplication.shared
        let style = StreamImage(scale: .direct, anchor: .topRight, flipX: true)
        let output = try XCTUnwrap(StreamWindow(target: nil, style: style))
        defer { output.close() }
        let options = StreamWindowOptions(opacity: 0.6, locked: true, shadow: false)
        output.options = options
        let bounds = CGRect(x: 0, y: 0, width: 16, height: 16)
        let frame = CIImage(color: .red).cropped(to: bounds)
        output.displayFrame(frame)
        XCTAssertTrue(output.holdFrame())
        let copy = try XCTUnwrap(output.currentFrame)
        XCTAssertFalse(copy === frame)
        XCTAssertEqual(copy.extent, bounds)
        let context = CIContext(options: [.useSoftwareRenderer: true])
        var pixel = [UInt8](repeating: 0, count: 4)
        context.render(copy, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 3, y: 4, width: 1, height: 1),
                       format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        XCTAssertEqual(pixel, [255, 0, 0, 255])
        XCTAssertEqual(output.options, options)
        XCTAssertTrue(output.style.flipX)
        XCTAssertEqual(output.style.anchor, .topRight)
        XCTAssertEqual(output.style.scale, .direct)
    }

    @MainActor
    func testSharedFrameCanBeRecycledWhileOneOutputIsPaused() throws {
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "需要 Metal 离屏绘图。")
        _ = NSApplication.shared
        let held = try XCTUnwrap(StreamWindow(target: nil, style: StreamImage()))
        let live = try XCTUnwrap(StreamWindow(target: nil, style: StreamImage()))
        defer { held.close(); live.close() }
        let input = try request()
        let first = StreamRoute(request: input, target: nil, title: "第一路")
        let second = StreamRoute(request: input, target: nil, title: "第二路")
        var routes = StreamRoutes()
        routes.add(first)
        routes.add(second)
        let session = StreamSession(routes: routes, windows: [first.id: held, second.id: live])
        var buffer: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(nil, 16, 16, kCVPixelFormatType_32BGRA, nil, &buffer), kCVReturnSuccess)
        let pixels = try XCTUnwrap(buffer)
        func fill(_ value: UInt32) throws {
            XCTAssertEqual(CVPixelBufferLockBaseAddress(pixels, []), kCVReturnSuccess)
            defer { CVPixelBufferUnlockBaseAddress(pixels, []) }
            let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(pixels))
            for y in 0..<16 {
                let row = base.advanced(by: y * CVPixelBufferGetBytesPerRow(pixels))
                row.initializeMemory(as: UInt32.self, repeating: value, count: 16)
            }
        }
        try fill(0xFFFF0000)
        session.deliver(CIImage(cvPixelBuffer: pixels), from: input)
        session.togglePlayback(first.id)
        XCTAssertTrue(session.routes.entries[0].paused)
        XCTAssertTrue(held.title.contains("已暂停"))
        session.deliver(nil, from: input)
        XCTAssertNil(live.currentFrame)
        try fill(0xFF0000FF)
        session.deliver(CIImage(cvPixelBuffer: pixels), from: input)
        let context = CIContext(options: [.useSoftwareRenderer: true])
        func sample(_ window: StreamWindow) throws -> [UInt8] {
            var pixel = [UInt8](repeating: 0, count: 4)
            context.render(try XCTUnwrap(window.currentFrame), toBitmap: &pixel, rowBytes: 4,
                           bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8,
                           colorSpace: CGColorSpaceCreateDeviceRGB())
            return pixel
        }
        XCTAssertEqual(try sample(held), [255, 0, 0, 255])
        XCTAssertEqual(try sample(live), [0, 0, 255, 255])
    }

    @MainActor
    func testResumeRequiresPermissionAndSuccessfulRevalidation() async throws {
        let route = StreamRoute(request: try request(), target: nil, title: "画中画")
        var routes = StreamRoutes()
        routes.add(route)
        _ = routes.pause(route.id)
        let session = StreamSession(routes: routes)
        session.editing = route.id
        session.style.rotation = 90
        session.options.locked = true
        await session.resume(route.id, allowed: { false }) { _ in
            XCTFail("未授权不得访问来源")
        }
        XCTAssertTrue(session.needsPermission)
        XCTAssertTrue(session.routes.outputs(for: route.request).isEmpty)

        await session.resume(route.id, allowed: { true }) { _ in
            XCTAssertTrue(session.busy)
            throw CocoaError(.fileNoSuchFile)
        }
        XCTAssertNotNil(session.message)
        XCTAssertFalse(session.needsPermission)
        XCTAssertTrue(session.routes.outputs(for: route.request).isEmpty)
        XCTAssertEqual(try session.preset(named: "测试", for: route.id).rotation, 90)
        session.leaveSourcePanel()
        XCTAssertTrue(session.routes.entries[0].paused)
        await session.resume(route.id, allowed: { true }) { output in
            XCTAssertEqual(output.id, route.id)
            await session.resume(route.id, allowed: { true }) { _ in XCTFail("不得重复启动") }
        }
        XCTAssertNil(session.message)
        XCTAssertFalse(session.busy)
        XCTAssertTrue(session.options.locked)
        XCTAssertEqual(session.style.rotation, 90)
        XCTAssertEqual(session.routes.outputs(for: route.request).map(\.id), [route.id])
        await session.resume(route.id, allowed: { true }) { _ in XCTFail("播放中不得重复启动") }
    }
}
