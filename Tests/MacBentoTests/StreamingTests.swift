/**
 * [INPUT]: 来源测试只用内存快照和路由。渲染测试使用离屏浮窗、合成颜色和内存色表
 * [OUTPUT]: 验证离页释放与迟到刷新、浮窗恢复与采集回收、像素映射、色表叠加和滤镜边界
 * [POS]: 防止串流的图像处理回归，独立于窗口和录屏授权
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import CoreImage
import Metal
import XCTest
@testable import MacBento

final class StreamingTests: XCTestCase {
    @MainActor
    private func playingSession() throws -> (StreamSession, StreamRoute) {
        let output = StreamRoute(request: try XCTUnwrap(request(.window(8))), target: nil, title: "播放中")
        var routes = StreamRoutes()
        routes.add(output)
        let session = StreamSession(routes: routes)
        session.editing = output.id
        return (session, output)
    }

    @MainActor
    func testLeavingSourcePanelReleasesSnapshotButKeepsPlayback() async throws {
        let (session, output) = try playingSession()
        weak var retained: StreamSession.SourceSnapshot?
        await session.refresh {
            let snapshot = StreamSession.SourceSnapshot(content: nil, items: [
                .init(id: .group(4), title: "窗口组"), .init(id: .window(12), title: "待选窗口")
            ])
            retained = snapshot
            return snapshot
        }
        XCTAssertNotNil(retained)
        XCTAssertEqual(session.items.count, 2)
        XCTAssertEqual(session.source, .group(4))
        session.selectedWindows = [12]

        session.leaveSourcePanel()

        XCTAssertNil(retained)
        XCTAssertTrue(session.items.isEmpty)
        XCTAssertNil(session.source)
        XCTAssertTrue(session.selectedWindows.isEmpty)
        XCTAssertEqual(session.routes.outputs(for: output.request).map(\.id), [output.id])
        XCTAssertEqual(session.editing, output.id)
    }

    @MainActor
    func testLeavingSourcePanelDuringRefreshDiscardsLateSnapshot() async throws {
        let (session, output) = try playingSession()
        weak var retained: StreamSession.SourceSnapshot?
        await session.refresh {
            XCTAssertTrue(session.busy)
            session.leaveSourcePanel()
            let snapshot = StreamSession.SourceSnapshot(content: nil, items: [
                .init(id: .window(15), title: "迟到的窗口名称")
            ])
            retained = snapshot
            return snapshot
        }

        XCTAssertNil(retained)
        XCTAssertTrue(session.items.isEmpty)
        XCTAssertNil(session.source)
        XCTAssertFalse(session.busy)
        XCTAssertEqual(session.routes.outputs(for: output.request).map(\.id), [output.id])
        XCTAssertEqual(session.editing, output.id)
    }

    @MainActor
    func testLeavingSourcePanelDoesNotLetOldReadReplaceNextVisit() async throws {
        let (session, output) = try playingSession()
        await session.refresh {
            session.leaveSourcePanel()
            await session.refresh {
                StreamSession.SourceSnapshot(content: nil, items: [.init(id: .window(15), title: "新窗口")])
            }
            return StreamSession.SourceSnapshot(content: nil, items: [.init(id: .window(12), title: "旧窗口")])
        }
        XCTAssertEqual(session.items.map(\.title), ["新窗口"])
        XCTAssertEqual(session.source, .window(15))
        XCTAssertFalse(session.busy)
        XCTAssertEqual(session.routes.outputs(for: output.request).map(\.id), [output.id])
    }

    @MainActor
    func testLeavingSourcePanelBeforeQueuedReadSkipsReader() async throws {
        let (session, output) = try playingSession()
        let read = Task { @MainActor in
            await session.refresh {
                XCTFail("离开来源页后不应启动读取")
                return StreamSession.SourceSnapshot(content: nil, items: [])
            }
        }
        read.cancel()
        session.leaveSourcePanel()
        await read.value
        XCTAssertTrue(session.items.isEmpty)
        XCTAssertFalse(session.busy)
        XCTAssertEqual(session.editing, output.id)
    }

    private func request(_ source: StreamSource, selection: Set<CGWindowID> = [],
                         fps: Int32 = 30, maxSide: Int = 1920, cursor: Bool = true) -> StreamRequest? {
        StreamRequest(source: source, selection: selection, available: [8, 12, 15],
                      fps: fps, maxSide: maxSide, cursor: cursor)
    }

    func testGroupNeverFallsBackToFullScreen() throws {
        XCTAssertNil(request(.group(4)))
        XCTAssertNil(request(.group(4), selection: [8, 99]))
        let group = try XCTUnwrap(request(.group(4), selection: [12, 8]))
        XCTAssertEqual(group.windows, [8, 12])
        XCTAssertEqual(group, request(.group(4), selection: [8, 12]))
        XCTAssertNotEqual(group, request(.group(4), selection: [8, 15]))
        XCTAssertNotEqual(group, request(.group(5), selection: [8, 12]))
        XCTAssertNotEqual(group, request(.screen(4)))
    }

    func testCaptureIdentityIncludesEveryCaptureSetting() throws {
        let input = try XCTUnwrap(request(.window(8)))
        XCTAssertEqual(input, request(.window(8), selection: [12, 15]))
        XCTAssertNotEqual(input, request(.window(12)))
        XCTAssertNotEqual(input, request(.window(8), fps: 60))
        XCTAssertNotEqual(input, request(.window(8), maxSide: 3840))
        XCTAssertNotEqual(input, request(.window(8), cursor: false))
    }

    func testOnlyLastOutputReleasesTheFeed() throws {
        var routes = StreamRoutes()
        let group = try XCTUnwrap(request(.group(1), selection: [12, 15]))
        let other = try XCTUnwrap(request(.screen(2)))
        let floating = StreamRoute(request: group, target: nil, title: "浮窗")
        let external = StreamRoute(request: group, target: 3, title: "外接屏")
        let independent = StreamRoute(request: other, target: nil, title: "独立画面")
        for route in [floating, external, independent] { routes.add(route) }
        XCTAssertEqual(routes.outputs(for: group).count, 2)
        XCTAssertEqual(routes.entries.filter { !$0.isConnected(to: [1, 2]) }.map(\.id), [external.id])
        XCTAssertEqual(routes.entries.filter { $0.isConnected(to: [2, 3]) }.map(\.id), [independent.id])
        XCTAssertNil(routes.remove(external.id))
        XCTAssertNil(routes.remove(external.id))
        XCTAssertEqual(routes.remove(floating.id), group)
        XCTAssertEqual(routes.entries.map(\.id), [independent.id])
        XCTAssertEqual(routes.remove(independent.id), other)
        XCTAssertTrue(routes.entries.isEmpty)
    }

    private let identity = """
    # 红色通道变化最快
    TITLE "identity"
    LUT_3D_SIZE 2
    DOMAIN_MIN 0 0 0
    DOMAIN_MAX 1 1 1
    0 0 0
    1 0 0
    0 1 0
    1 1 0
    0 0 1
    1 0 1
    0 1 1
    1 1 1 # 白色
    """

    func testCubeConversion() throws {
        let cube = try StreamCube(name: "identity.cube", text: identity)
        XCTAssertEqual(cube.dimension, 2)
        XCTAssertEqual(cube.data.count, 8 * 4 * MemoryLayout<Float>.stride)
        XCTAssertEqual(cube.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)[4..<8]) },
                       [1, 0, 0, 1])
    }

    func testPixelOutput() throws {
        let cube = try StreamCube(name: "identity.cube", text: identity)
        let bounds = CGRect(x: 0, y: 0, width: 16, height: 16)
        let red = CIImage(color: .red).cropped(to: bounds)
        let context = CIContext(options: [.useSoftwareRenderer: true])
        try XCTSkipIf(context.createCGImage(red, from: bounds) == nil, "当前环境无法渲染 Core Image 测试图。")
        func pixel(_ mode: StreamImage.ColorMode) -> [UInt8] {
            var result = [UInt8](repeating: 0, count: 4)
            let image = StreamImage(color: mode, cube: cube).render(red, in: bounds)
            context.render(image, toBitmap: &result, rowBytes: 4,
                           bounds: CGRect(x: 8, y: 8, width: 1, height: 1),
                           format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
            return result
        }
        XCTAssertEqual(pixel(.custom), [255, 0, 0, 255])
        XCTAssertEqual(pixel(.invert), [0, 255, 255, 255])
    }

    func testRejectsInvalidTablesWithoutAllocatingUntrustedSizes() {
        for text in [String(identity.dropLast(15)), identity + "\n1 0 0",
                     identity.replacingOccurrences(of: "1 1 1", with: "nan 1 1"),
                     identity.replacingOccurrences(of: "DOMAIN_MIN 0", with: "DOMAIN_MIN -1"),
                     "LUT_3D_SIZE 65535", "", "0 0 0"] {
            XCTAssertThrowsError(try StreamCube(name: "bad.cube", text: text))
        }
    }

    func testCenteringCroppingAndMirroring() {
        let source = CGRect(x: 8, y: 10, width: 200, height: 100)
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        var style = StreamImage()
        XCTAssertEqual(source.applying(style.transform(from: source, to: bounds)),
                       CGRect(x: 0, y: 25, width: 100, height: 50))
        style.scale = .fill
        XCTAssertEqual(source.applying(style.transform(from: source, to: bounds)),
                       CGRect(x: -50, y: 0, width: 200, height: 100))
        style.flipX = true
        style.flipY = true
        XCTAssertEqual(source.origin.applying(style.transform(from: source, to: bounds)),
                       CGPoint(x: 150, y: 100))
    }

    func testCropCoordinatesAndSinglePixelMinimum() {
        let frame = CGRect(x: 8, y: 12, width: 200, height: 100)
        let crop = StreamCrop.drag(from: CGPoint(x: 90, y: 30), to: CGPoint(x: 30, y: -12),
                                   in: CGSize(width: 120, height: 60))
        XCTAssertEqual(crop, StreamCrop(x: 0.25, y: 0, width: 0.5, height: 0.5))
        XCTAssertEqual(crop.pixels(in: frame), CGRect(x: 58, y: 62, width: 100, height: 50))
        XCTAssertEqual(StreamCrop(x: 1, y: 1, width: 0, height: 0).pixels(in: frame),
                       CGRect(x: 207, y: 12, width: 1, height: 1))
    }

    func testInvisibleWindowsNeverBlockClicks() {
        var options = StreamWindowOptions()
        XCTAssertFalse(options.ignoresMouse)
        options.opacity = 0
        XCTAssertTrue(options.ignoresMouse)
        options.opacity = 0.5
        XCTAssertFalse(options.ignoresMouse)
        options.clickThrough = true
        XCTAssertTrue(options.ignoresMouse)
    }

    @MainActor
    func testRestoringControlsKeepsTheFrameAndItsStyle() throws {
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "当前环境无法绘制离屏浮窗。")
        _ = NSApplication.shared
        let style = StreamImage(scale: .direct, anchor: .topRight, flipX: true)
        let output = try XCTUnwrap(StreamWindow(target: nil, style: style))
        defer { output.close() }
        let frame = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 16, height: 16))
        output.displayFrame(frame)
        output.options = StreamWindowOptions(opacity: 0, clickThrough: true, locked: true,
                                             titleBar: false, shadow: false, floating: false)
        XCTAssertTrue(output.ignoresMouseEvents)
        XCTAssertFalse(output.isMovable)
        XCTAssertFalse(output.hasShadow)
        XCTAssertFalse(output.styleMask.contains(.titled))
        output.restoreControls()
        XCTAssertTrue(output.currentFrame === frame)
        XCTAssertTrue(output.style.flipX)
        XCTAssertEqual(output.style.scale, .direct)
        XCTAssertEqual(output.style.anchor, .topRight)
        XCTAssertEqual(output.alphaValue, 1)
        XCTAssertEqual(output.level, .floating)
        XCTAssertTrue(output.isMovable)
        XCTAssertTrue(output.hasShadow)
        XCTAssertTrue(output.styleMask.contains(.titled))
        XCTAssertFalse(output.ignoresMouseEvents)
    }

    func testPixelMappingAndAnchorAcrossOddSizes() {
        let source = CGRect(x: 8, y: 10, width: 9, height: 6)
        let target = CGRect(x: 0, y: 0, width: 30, height: 25)
        var style = StreamImage(scale: .direct, zoom: 2)
        XCTAssertEqual(source.applying(style.transform(from: source, to: target)),
                       CGRect(x: 10, y: 9, width: 9, height: 6))
        style.scale = .integer
        style.anchor = .topRight
        XCTAssertEqual(source.applying(style.transform(from: source, to: target)),
                       CGRect(x: 3, y: 7, width: 27, height: 18))
        style.flipX = true
        XCTAssertEqual(source.origin.applying(style.transform(from: source, to: target)),
                       CGPoint(x: 30, y: 7))
        style.scale = .stretch
        style.zoom = 1
        let stretched = source.applying(style.transform(from: source, to: target))
        XCTAssertEqual(stretched.minX, target.minX, accuracy: 0.000001)
        XCTAssertEqual(stretched.minY, target.minY, accuracy: 0.000001)
        XCTAssertEqual(stretched.width, target.width, accuracy: 0.000001)
        XCTAssertEqual(stretched.height, target.height, accuracy: 0.000001)
    }

    func testCropAndIntegerScalingPreserveSharpColorBoundary() throws {
        let context = CIContext(options: [.useSoftwareRenderer: true])
        let red = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 1, width: 1, height: 1))
        let blue = CIImage(color: .blue).cropped(to: CGRect(x: 0, y: 0, width: 2, height: 2))
        let input = red.composited(over: blue)
        try XCTSkipIf(context.createCGImage(input, from: input.extent) == nil, "无法渲染合成图。")
        let style = StreamImage(scale: .integer, crop: StreamCrop(height: 0.5))
        let bounds = CGRect(x: 0, y: 0, width: 6, height: 3)
        let output = style.render(input, in: bounds)
        var pixels = [UInt8](repeating: 0, count: 24)
        context.render(output, toBitmap: &pixels, rowBytes: 24,
                       bounds: CGRect(x: 0, y: 1, width: 6, height: 1),
                       format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        XCTAssertEqual(pixels, [255, 0, 0, 255, 255, 0, 0, 255, 255, 0, 0, 255,
                                0, 0, 255, 255, 0, 0, 255, 255, 0, 0, 255, 255])
    }

    // MARK: - 视频滤镜只用内存合成图。旁路时原样返回同一个图像对象。

    private func filterContext() throws -> CIContext {
        let context = CIContext(options: [
            .useSoftwareRenderer: true, .workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!
        ])
        let probe = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 2, height: 2))
        try XCTSkipIf(context.createCGImage(probe, from: probe.extent) == nil, "当前环境无法渲染合成图。")
        return context
    }

    private func pixel(_ image: CIImage, _ context: CIContext, at point: CGPoint = CGPoint(x: 8, y: 8)) -> [UInt8] {
        var rgba = [UInt8](repeating: 0, count: 4)
        context.render(image, toBitmap: &rgba, rowBytes: 4,
                       bounds: CGRect(origin: point, size: CGSize(width: 1, height: 1)),
                       format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        return rgba
    }

    func testVideoFilterBoundariesAndBypass() {
        let input = CIImage(color: .red)
        var filters = StreamVideoFilters()
        for knob in StreamAdjustment.allCases {
            let spec = knob.spec
            XCTAssertEqual(filters[knob], spec.neutral)
            filters[knob] = spec.range.upperBound + 1
            XCTAssertEqual(filters[knob], spec.range.upperBound)
            filters[knob] = .nan
            filters[knob] = -.infinity
            XCTAssertEqual(filters[knob], spec.range.upperBound)
            filters[knob] = spec.range.lowerBound - 1
            XCTAssertEqual(filters[knob], spec.range.lowerBound)
        }
        filters[.colorPosterize] = 3.9
        XCTAssertEqual(filters[.colorPosterize], 4)
        filters.invert = true
        XCTAssertFalse(filters.enabled)
        XCTAssertTrue(filters.apply(to: input) === input)
        filters.enabled = true
        filters.reset()
        XCTAssertTrue(filters.enabled)
        XCTAssertTrue(filters.values.isEmpty)
        XCTAssertTrue(filters.apply(to: input) === input)
    }

    func testWindowFiltersRespectCubeAndLeaveSiblingUntouched() throws {
        let context = try filterContext()
        let cube = try StreamCube(name: "green.cube", text: identity.replacingOccurrences(of: "1 0 0", with: "0 1 0"))
        let base = StreamImage(scale: .direct, flipX: true, color: .custom, cube: cube)
        var edited = base
        edited.filters.invert = true
        let bounds = CGRect(x: 0, y: 0, width: 16, height: 16)
        let input = CIImage(color: .red).cropped(to: bounds)
        XCTAssertEqual(pixel(edited.render(input, in: bounds), context), [0, 255, 0, 255])
        edited.filters.enabled = true
        XCTAssertEqual(pixel(edited.render(input, in: bounds), context), [255, 0, 255, 255])
        XCTAssertEqual(pixel(base.render(input, in: bounds), context), [0, 255, 0, 255])
        edited.filters.reset()
        XCTAssertEqual(edited.cube?.name, "green.cube")
        XCTAssertTrue(edited.flipX)
        XCTAssertEqual(pixel(edited.render(input, in: bounds), context), [0, 255, 0, 255])
    }

    func testBlendStrengthUsesFilteredAndBlendedEndpoints() throws {
        let context = try filterContext()
        let input = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 16, height: 16))
        var filters = StreamVideoFilters()
        filters.enabled = true
        filters.invert = true
        filters.blendModeEnabled = true
        filters.blendMode = .multiply
        filters[.blendStrength] = 0
        XCTAssertEqual(pixel(filters.apply(to: input), context), [0, 255, 255, 255])
        filters[.blendStrength] = 0.5
        let middle = pixel(filters.apply(to: input), context)
        XCTAssertEqual(middle[0], 0)
        XCTAssertEqual(Int(middle[1]), 128, accuracy: 1)
        XCTAssertEqual(Int(middle[2]), 128, accuracy: 1)
        filters[.blendStrength] = 1
        XCTAssertEqual(pixel(filters.apply(to: input), context), [0, 0, 0, 255])
        filters.blendModeEnabled = false
        XCTAssertEqual(pixel(filters.apply(to: input), context), [0, 255, 255, 255])
    }

    func testExposureTemperatureAndLetterboxPixels() throws {
        let context = try filterContext()
        let gray = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5))
            .cropped(to: CGRect(x: 0, y: 0, width: 16, height: 8))
        let bounds = CGRect(x: 0, y: 0, width: 16, height: 16)
        var style = StreamImage()
        style.filters.enabled = true
        style.filters[.brightness] = 0.25
        style.filters[.gaussianBlur] = 6
        let bright = style.render(gray, in: bounds)
        XCTAssertGreaterThan(pixel(bright, context)[0], 150)
        XCTAssertEqual(pixel(bright, context, at: CGPoint(x: 8, y: 1)), [0, 0, 0, 255])
        style.filters.reset()
        style.filters[.temperature] = 3000
        let warm = pixel(style.render(gray, in: bounds), context)
        XCTAssertGreaterThan(warm[0], warm[2])
    }

    func testEveryVideoFilterRendersWithFiniteBounds() throws {
        let context = try filterContext()
        let bounds = CGRect(x: 3, y: 5, width: 24, height: 24)
        let input = CIImage(color: .red).cropped(to: CGRect(x: 3, y: 5, width: 12, height: 24))
            .composited(over: CIImage(color: .blue).cropped(to: bounds))
        func check(_ label: String, _ configure: (inout StreamVideoFilters) -> Void) {
            var filters = StreamVideoFilters()
            filters.enabled = true
            configure(&filters)
            let result = filters.apply(to: input)
            XCTAssertEqual(result.extent, bounds, label)
            XCTAssertNotNil(context.createCGImage(result, from: bounds), label)
        }
        for control in StreamAdjustment.allCases where control != .blendStrength {
            let spec = control.spec
            check(control.rawValue) {
                $0[control] = spec.neutral == spec.range.upperBound ? spec.range.lowerBound : spec.range.upperBound
            }
        }
        for property in [\StreamVideoFilters.median, \.comic, \.thermal, \.xRay, \.invert] {
            check(String(describing: property)) { $0[keyPath: property] = true }
        }
        for mode in StreamVideoFilters.Photo.allCases {
            check(mode.rawValue) {
                $0.photoEffectEnabled = true
                $0.photoEffect = mode
            }
        }
        for mode in StreamVideoFilters.Blend.allCases {
            check(mode.rawValue) {
                $0.blendModeEnabled = true
                $0.blendMode = mode
                $0.invert = true
            }
        }
    }
}
