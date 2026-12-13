/**
 * [INPUT]: 使用合成帧、模拟屏幕身份和记录坐标的替身。
 * [OUTPUT]: 验证画中画反算位置与实际渲染一致。拒绝黑边、受限来源和失效指令。
 * [POS]: 串流指针离线回归。不读取桌面，不移动系统指针。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import CoreImage
import Metal
import XCTest
@testable import MacBento

final class StreamPointerTests: XCTestCase {
    private let desktop = CGRect(x: -1600, y: -300, width: 1600, height: 900)
    private var source: StreamPointerSource { .init(id: 7, uuid: "A", bounds: desktop, rotation: 0) }
    private let frame = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 800, height: 450))
    private let view = CGRect(x: 0, y: 0, width: 400, height: 300)

    private func request(_ origin: StreamSource = .screen(7)) throws -> StreamRequest {
        let input = try XCTUnwrap(StreamRequest(source: origin, selection: [12], available: [12],
                                                fps: 30, maxSide: 1920, cursor: false))
        let owners: [CGWindowID: pid_t] = origin == .screen(7) ? [:] : [12: 43]
        return try XCTUnwrap(input.bound(display: origin.display == nil ? nil : "A", owners: owners))
    }

    private func pointer(_ x: CGFloat, _ y: CGFloat, style: StreamImage = StreamImage(),
                         flipped: Bool = false) -> StreamPointer? {
        StreamPointer(source: source, at: CGPoint(x: x, y: y), view: view, flipped: flipped,
                      drawable: CGSize(width: 800, height: 600), frame: frame, style: style)
    }

    func testFitSkipsBarsAndMapsToQuartzPoints() throws {
        XCTAssertNil(pointer(110, 30))
        XCTAssertNil(pointer(110, 270))
        XCTAssertNil(pointer(-1, 150))
        XCTAssertNil(pointer(.nan, 150))
        XCTAssertEqual(try XCTUnwrap(pointer(100, 206.25)).point, CGPoint(x: -1200, y: -75))
        XCTAssertEqual(pointer(100, 206.25), pointer(100, 93.75, flipped: true))
        let edge = try XCTUnwrap(pointer(0, 37.5, style: StreamImage(flipX: true)))
        XCTAssertTrue(desktop.contains(edge.point))
        XCTAssertEqual(pointer(0, 0, style: StreamImage(scale: .stretch), flipped: true)?.point, desktop.origin)
    }

    func testWideFrameAllowsShortSideRoundingButNotAspectChange() throws {
        let wide = StreamPointerSource(id: 7, uuid: "A", bounds: CGRect(x: 0, y: 0, width: 5120, height: 1441),
                                       rotation: 0)
        func click(_ height: CGFloat) -> StreamPointer? {
            let image = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 1920, height: height))
            return StreamPointer(source: wide, at: CGPoint(x: 200, y: 150), view: view, flipped: false,
                                 drawable: view.size, frame: image, style: StreamImage())
        }
        XCTAssertNotNil(click(540))
        XCTAssertNil(click(1080))
    }

    func testCropRotationMirrorAndZoomUseOriginalDesktop() throws {
        // 选区内的左 1/4、上 1/3 对应原屏的左 3/8、上 2/5。
        var style = StreamImage(scale: .stretch, crop: StreamCrop(x: 0.25, y: 0.2, width: 0.5, height: 0.6))
        let positions: [(Int, CGFloat, CGFloat)] = [(0, 100, 200), (90, 800.0 / 3, 225),
                                                   (180, 300, 100), (270, 400.0 / 3, 75)]
        for (rotation, x, y) in positions {
            style.rotation = rotation
            for mirror in [false, true] {
                for flip in [false, true] {
                    style.flipX = mirror
                    style.flipY = flip
                    let point = try XCTUnwrap(pointer(mirror ? 400 - x : x, flip ? 300 - y : y, style: style)).point
                    XCTAssertEqual(point.x, -1000, accuracy: 0.001)
                    XCTAssertEqual(point.y, 60, accuracy: 0.001)
                }
            }
        }
        let zoomed = StreamImage(scale: .fill, zoom: 2, anchor: .topLeft)
        XCTAssertEqual(try XCTUnwrap(pointer(200, 150, style: zoomed)).point, CGPoint(x: -1300, y: -75))
    }

    func testPixelModesAndAllAnchorsMatchRenderedMarkers() throws {
        let small = CGRect(x: 0, y: 0, width: 16, height: 9)
        let output = CGRect(x: 0, y: 0, width: 29, height: 33)
        let marker = CGRect(x: 5, y: 2, width: 2, height: 2)
        let input = CIImage(color: .red).cropped(to: marker)
            .composited(over: CIImage(color: .green).cropped(to: small))
        let context = CIContext(options: [.useSoftwareRenderer: true])
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        for mode in [StreamImage.Scale.direct, .integer] {
            for anchor in StreamAnchor.allCases {
                let style = StreamImage(scale: mode, anchor: anchor, flipX: true, rotation: 90)
                let image = style.render(input, in: output)
                var bytes = [UInt8](repeating: 0, count: 29 * 33 * 4)
                context.render(image, toBitmap: &bytes, rowBytes: 29 * 4, bounds: output,
                               format: .RGBA8, colorSpace: colorSpace)
                var hits = 0
                // 位图从顶部开始存行，按原点在左上的视图回放。
                for pixel in 0..<(29 * 33) {
                    let point = CGPoint(x: CGFloat(pixel % 29) + 0.5, y: CGFloat(pixel / 29) + 0.5)
                    let click = StreamPointer(source: source, at: point, view: output, flipped: true,
                                              drawable: output.size, frame: input, style: style)
                    if bytes[pixel * 4] > 128 {
                        hits += 1
                        let mapped = try XCTUnwrap(click).point
                        let original = CGPoint(x: (mapped.x - desktop.minX) / 100,
                                               y: (desktop.maxY - mapped.y) / 100)
                        XCTAssertTrue(marker.contains(original))
                    } else if bytes[pixel * 4 + 1] == 0 {
                        XCTAssertNil(click)
                    }
                }
                XCTAssertGreaterThan(hits, 0)
            }
        }
    }

    func testScreenIdentityAndSourcePrivacy() throws {
        let screen = try request()
        let route = StreamRoute(request: screen, target: nil, title: "画中画")
        XCTAssertTrue(route.supportsPointer)
        XCTAssertFalse(StreamRoute(request: screen, target: nil, title: "冻结", paused: true).supportsPointer)
        XCTAssertFalse(StreamRoute(request: screen, target: 9, title: "全屏").supportsPointer)
        for origin in [StreamSource.window(12), .group(7)] {
            let input = try request(origin)
            XCTAssertFalse(StreamRoute(request: input, target: nil, title: "窗口").supportsPointer)
            XCTAssertNil(StreamPointerSource.verified(for: input, contentSize: desktop.size) { _ in
                XCTFail("窗口和窗口组不应查询原屏")
                return self.source
            })
        }
        XCTAssertEqual(StreamPointerSource.verified(for: screen, contentSize: desktop.size) { _ in source }, source)
        XCTAssertNil(StreamPointerSource.verified(for: screen, contentSize: .zero) { _ in source })
        let other = StreamPointerSource(id: 7, uuid: "B", bounds: desktop, rotation: 0)
        XCTAssertNil(StreamPointerSource.verified(for: screen, contentSize: desktop.size) { _ in other })
    }

    func testStaleMenuAndChangedDisplayNeverInvokeMover() throws {
        let click = try XCTUnwrap(pointer(100, 150))
        var moved: [CGPoint] = []
        func move(_ current: StreamPointer?, _ display: StreamPointerSource?) -> Bool {
            click.move(ifCurrent: current, read: { _ in display }, warp: { moved.append($0); return .success })
        }
        XCTAssertFalse(move(nil, source))
        XCTAssertFalse(move(pointer(300, 150), source))
        XCTAssertFalse(move(click, nil))
        XCTAssertFalse(move(click, StreamPointerSource(id: 7, uuid: "B", bounds: desktop, rotation: 0)))
        XCTAssertFalse(move(click, StreamPointerSource(id: 7, uuid: "A", bounds: desktop.offsetBy(dx: 1, dy: 0), rotation: 0)))
        XCTAssertFalse(move(click, StreamPointerSource(id: 7, uuid: "A", bounds: desktop, rotation: 180)))
        XCTAssertTrue(moved.isEmpty)
        XCTAssertTrue(move(click, source))
        XCTAssertEqual(moved, [CGPoint(x: -1200, y: 150)])
        XCTAssertFalse(click.move(ifCurrent: click, read: { _ in source }, warp: { _ in .failure }))
    }

    @MainActor
    func testHintRequiresActiveInteractivePictureInPicture() throws {
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "需要 Metal 离屏绘图。")
        _ = NSApplication.shared
        let window = try XCTUnwrap(StreamWindow(target: nil, style: StreamImage()))
        defer { window.close() }
        let route = StreamRoute(request: try request(), target: nil, title: "合成屏幕")
        var routes = StreamRoutes()
        routes.add(route)
        let session = StreamSession(routes: routes, windows: [route.id: window])
        XCTAssertFalse(session.showsPointerHint(route))
        window.pointerSource = source
        XCTAssertTrue(session.showsPointerHint(route))
        window.options.opacity = 0
        XCTAssertFalse(session.showsPointerHint(route))
        window.options = StreamWindowOptions(clickThrough: true)
        XCTAssertFalse(session.showsPointerHint(route))
        window.options = StreamWindowOptions()
        session.togglePlayback(route.id)
        XCTAssertNil(window.pointerSource)
        XCTAssertFalse(session.showsPointerHint(route))
    }
}
