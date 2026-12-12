/**
 * [INPUT]: 通过异步读取器取得候选来源快照。ScreenCaptureKit 独立提供各路无音频视频帧
 * [OUTPUT]: StreamSession 离页时释放候选来源，只向当前输出套用画面预设，独立启停各路输出并提供恢复命令
 * [POS]: 读取来源与启动串流互斥。离页仅使当前读取失效，不影响共享采集、输出和恢复命令
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import CoreImage
import ScreenCaptureKit

@MainActor
final class StreamSession: NSObject, ObservableObject, NSWindowDelegate, SCStreamDelegate, SCStreamOutput {
    static let shared = StreamSession()

    struct Item: Identifiable {
        let id: StreamSource
        let title: String
    }

    final class SourceSnapshot {
        let content: SCShareableContent?
        let items: [Item]

        init(content: SCShareableContent?, items: [Item]) {
            self.content = content
            self.items = items
        }
    }

    private enum Operation: Equatable {
        case idle
        case reading(UUID)
        case starting
    }

    @Published private var sources: SourceSnapshot?
    var items: [Item] { sources?.items ?? [] }
    @Published private(set) var targets: [NSScreen] = []
    @Published private var operation = Operation.idle
    var busy: Bool { operation != .idle }
    @Published private(set) var routes = StreamRoutes()
    @Published private(set) var needsPermission = false
    @Published var message: String?
    @Published var source: StreamSource? {
        didSet {
            if let target, source?.display == target { self.target = nil }
            if source != oldValue { selectedWindows = [] }
        }
    }
    @Published var selectedWindows: Set<CGWindowID> = []
    @Published var target: CGDirectDisplayID?
    @Published var fps: Int32 = 30
    @Published var maxSide = 1920
    @Published var cursor = true
    @Published var editing: UUID? {
        didSet {
            let output = editing.flatMap { windows[$0] }
            style = output?.style ?? defaultStyle
            options = output?.options ?? StreamWindowOptions()
        }
    }
    @Published var options = StreamWindowOptions() {
        didSet {
            if let editing { windows[editing]?.options = options }
        }
    }
    @Published var style = StreamImage() {
        didSet {
            if let editing { windows[editing]?.style = style }
            else { defaultStyle = style }
        }
    }

    private var defaultStyle = StreamImage()
    private var feeds: [StreamRequest: SCStream] = [:]
    private var windows: [UUID: StreamWindow] = [:]
    private var sequence = 0
    private var restoreItem: NSMenuItem?

    init(routes: StreamRoutes) {
        super.init()
        self.routes = routes
    }

    private override convenience init() {
        self.init(routes: StreamRoutes())
        targets = NSScreen.screens
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged(_:)),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(applicationWillTerminate(_:)),
            name: NSApplication.willTerminateNotification, object: nil
        )
    }

    @objc private func applicationWillTerminate(_ notification: Notification) { stopAll() }

    @objc private func screensChanged(_ notification: Notification) {
        targets = NSScreen.screens
        let ids = Set(targets.compactMap(\.streamID))
        for route in routes.entries {
            if !route.isConnected(to: ids) {
                stop(route.id)
                message = "屏幕已断开，已停止对应串流。"
            } else if let id = route.target, let screen = targets.first(where: { $0.streamID == id }) {
                windows[route.id]?.setFrame(screen.frame, display: true)
            }
        }
        if let target, !ids.contains(target) { self.target = nil }
        if let id = source?.display, !ids.contains(id) { source = nil }
        if let sources {
            let remaining = sources.items.filter { item in item.id.display.map(ids.contains) ?? true }
            self.sources = SourceSnapshot(content: sources.content, items: remaining)
        }
    }

    // MARK: - 仅来源页持有候选清单。播放窗口直接使用启动时选定的采集流。

    private func readSources() async throws -> SourceSnapshot {
        let list = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        try Task.checkCancellation()
        let screens: [Item] = list.displays.flatMap { display in
            let name = targets.first { $0.streamID == display.displayID }?.localizedName ?? "显示器"
            return [
                Item(id: .screen(display.displayID), title: "\(name) · \(display.width) × \(display.height)"),
                Item(id: .group(display.displayID), title: "窗口组 · \(name)")
            ]
        }
        let available: [Item] = list.windows.compactMap { win in
            guard win.windowLayer == 0, !win.frame.isEmpty, let app = win.owningApplication,
                  app.processID != ProcessInfo.processInfo.processIdentifier else { return nil }
            let title = win.title.flatMap { $0.isEmpty ? nil : $0 } ?? "窗口 \(win.windowID)"
            return Item(id: .window(win.windowID), title: "\(app.applicationName) · \(title)")
        }
        let ordered = available.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        return SourceSnapshot(content: list, items: screens + ordered)
    }

    func leaveSourcePanel() {
        if case .reading = operation { operation = .idle }
        sources = nil
        source = nil
        selectedWindows.removeAll()
        needsPermission = false
        message = nil
    }

    func refresh() async {
        await refresh(read: readSources)
    }

    func refresh(read: @MainActor () async throws -> SourceSnapshot) async {
        guard !busy, !Task.isCancelled else { return }
        let current = Operation.reading(UUID())
        operation = current
        defer { if operation == current { operation = .idle } }
        message = nil
        needsPermission = false
        do {
            let result = try await read()
            guard operation == current, !Task.isCancelled else { return }
            sources = result
            if !items.contains(where: { $0.id == source }) { source = items.first?.id }
            selectedWindows.formIntersection(groupIDs)
            if items.isEmpty { message = "未找到可用的屏幕或窗口。" }
        } catch {
            guard operation == current, !Task.isCancelled else { return }
            sources = nil
            source = nil
            needsPermission = !CGPreflightScreenCaptureAccess()
            message = needsPermission ? "请在系统设置中允许屏幕录制，再重新打开应用。" : error.localizedDescription
        }
    }

    var groupItems: [Item] {
        guard case let .group(id) = source, let content = sources?.content,
              let display = content.displays.first(where: { $0.displayID == id }) else { return [] }
        let visible = Set(content.windows.filter { $0.frame.intersects(display.frame) }.map(\.windowID))
        return items.filter {
            if case let .window(id) = $0.id { return visible.contains(id) }
            return false
        }
    }

    private var groupIDs: Set<CGWindowID> {
        Set(groupItems.compactMap {
            if case let .window(id) = $0.id { return id }
            return nil
        })
    }

    var request: StreamRequest? {
        StreamRequest(source: source, selection: selectedWindows, available: groupIDs,
                      fps: fps, maxSide: maxSide, cursor: cursor)
    }

    private func filter(for request: StreamRequest) -> SCContentFilter? {
        guard let content = sources?.content else { return nil }
        switch request.source {
        case let .screen(id):
            let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
            guard !own.isEmpty, let display = content.displays.first(where: { $0.displayID == id })
                else { return nil }
            return SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
        case let .window(id):
            guard let win = content.windows.first(where: { $0.windowID == id }) else { return nil }
            return SCContentFilter(desktopIndependentWindow: win)
        case let .group(id):
            let included = content.windows.filter { request.windows.contains($0.windowID) }
            guard let display = content.displays.first(where: { $0.displayID == id }),
                  included.count == request.windows.count, !included.isEmpty else { return nil }
            return SCContentFilter(display: display, including: included)
        }
    }

    private func configuration(_ filter: SCContentFilter, for request: StreamRequest) -> SCStreamConfiguration {
        let config = SCStreamConfiguration()
        let size = filter.contentRect.size
        let native = CGFloat(filter.pointPixelScale)
        let scale = request.maxSide == 0 ? native : min(native, CGFloat(request.maxSide) / max(size.width, size.height))
        config.width = max(2, Int((size.width * scale).rounded()))
        config.height = max(2, Int((size.height * scale).rounded()))
        config.minimumFrameInterval = CMTime(value: 1, timescale: request.fps)
        config.queueDepth = 3
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.capturesAudio = false
        config.showsCursor = request.cursor
        config.scalesToFit = true
        config.preservesAspectRatio = true
        config.ignoreShadowsSingleWindow = true
        config.streamName = "MacBento · 本地串流"
        return config
    }

    // MARK: - 相同采集请求共用一条流。每个输出独立持有画面设置。

    func start() async {
        guard !busy, let request else { return }
        guard let filter = filter(for: request), !filter.contentRect.isEmpty else {
            message = "来源不可用。请刷新列表并重新选择。"
            return
        }
        let screen = target.flatMap { id in targets.first { $0.streamID == id } }
        guard target == nil || screen != nil else {
            message = "未找到目标屏幕。"
            return
        }
        guard let output = StreamWindow(target: screen, style: defaultStyle) else {
            message = "当前设备无法使用 Metal 绘图。"
            return
        }
        operation = .starting
        defer { operation = .idle }
        message = nil
        sequence += 1
        let title = items.first { $0.id == request.source }?.title ?? "本地串流"
        let route = StreamRoute(request: request, target: target, title: "\(sequence) · \(title)")
        output.delegate = self
        output.title = route.title
        if target == nil, let prior = routes.entries.last(where: { $0.target == nil }),
           let frame = windows[prior.id]?.frame {
            output.cascadeTopLeft(from: CGPoint(x: frame.minX + 22, y: frame.maxY - 22))
        }

        let previous = routes.outputs(for: request).first
        windows[route.id] = output
        routes.add(route)
        syncRestoreCommand()
        if let previous {
            // 静止桌面不再发新帧。复用已有帧，避免第二个输出长期黑屏。
            output.displayFrame(windows[previous.id]?.currentFrame)
        } else {
            let config = configuration(filter, for: request)
            let capture = SCStream(filter: filter, configuration: config, delegate: self)
            feeds[request] = capture
            do {
                try capture.addStreamOutput(self, type: .screen, sampleHandlerQueue: .main)
                try await capture.startCapture()
                guard feeds[request] === capture else {
                    try? await capture.stopCapture()
                    return
                }
            } catch {
                if feeds[request] === capture { finish(request, error: error) }
                return
            }
        }
        editing = route.id
        output.makeKeyAndOrderFront(nil)
    }

    func show(_ id: UUID) {
        editing = id
        windows[id]?.makeKeyAndOrderFront(nil)
    }

    func cropPreview() -> CGImage? {
        editing.flatMap { windows[$0]?.cropPreview() }
    }

    // MARK: - 预设仅作用于已选输出。切换或关闭窗口后不写入默认画面。

    func isEditing(_ output: UUID) -> Bool {
        editing == output && routes.entries.contains { $0.id == output }
    }

    func preset(named name: String, for output: UUID) throws -> StreamPreset {
        guard isEditing(output) else { throw StreamPresetError.inactive }
        return try StreamPreset(name: name, style: style)
    }

    func apply(_ preset: StreamPreset, to output: UUID) throws {
        guard isEditing(output) else { throw StreamPresetError.inactive }
        style = try preset.applying(to: style)
    }

    func place(_ anchor: StreamAnchor, on screen: NSScreen? = nil) {
        if let editing { windows[editing]?.place(anchor, on: screen) }
    }

    func needsRestore(_ id: UUID) -> Bool {
        guard let output = windows[id] else { return false }
        return output.options != StreamWindowOptions()
    }

    func restoreWindow(_ id: UUID) {
        if editing != id { objectWillChange.send() }
        windows[id]?.restoreControls()
        if editing == id { options = StreamWindowOptions() }
    }

    // MARK: - 穿透窗口无法点击，恢复入口挂在应用菜单，控制窗口关闭时仍保留。

    @objc private func restoreAllWindows() {
        for route in routes.entries where needsRestore(route.id) { restoreWindow(route.id) }
    }

    private func syncRestoreCommand() {
        if routes.entries.isEmpty {
            if let restoreItem { restoreItem.menu?.removeItem(restoreItem) }
            restoreItem = nil
        } else if restoreItem == nil, let menu = NSApp.windowsMenu {
            let item = menu.addItem(withTitle: "恢复所有串流窗口", action: #selector(restoreAllWindows),
                                    keyEquivalent: "r")
            item.target = self
            item.keyEquivalentModifierMask = [.command, .option]
            restoreItem = item
        }
    }

    func stopAll() {
        for route in routes.entries { stop(route.id) }
    }

    func stop(_ id: UUID, alreadyClosing: Bool = false) {
        guard let output = windows.removeValue(forKey: id) else { return }
        output.delegate = nil
        output.displayFrame(nil)
        if !alreadyClosing { output.close() }
        if editing == id { editing = nil }
        let released = routes.remove(id)
        syncRestoreCommand()
        guard let request = released, let capture = feeds.removeValue(forKey: request) else { return }
        try? capture.removeStreamOutput(self, type: .screen)
        capture.stopCapture { [weak self] error in
            guard let error else { return }
            Task { @MainActor in self?.message = error.localizedDescription }
        }
    }

    private func finish(_ request: StreamRequest, error: Error) {
        try? feeds.removeValue(forKey: request)?.removeStreamOutput(self, type: .screen)
        for route in routes.outputs(for: request) { stop(route.id) }
        message = error.localizedDescription
    }

    func windowWillClose(_ notification: Notification) {
        guard let output = notification.object as? StreamWindow,
              let id = windows.first(where: { $0.value === output })?.key else { return }
        stop(id, alreadyClosing: true)
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor in
            guard let request = self.feeds.first(where: { $0.value === stream })?.key else { return }
            self.finish(request, error: error)
        }
    }

    @available(macOS 15.2, *)
    nonisolated func streamDidBecomeInactive(_ stream: SCStream) {
        Task { @MainActor in
            guard let request = self.feeds.first(where: { $0.value === stream })?.key else { return }
            if case .screen = request.source { return }
            for route in self.routes.outputs(for: request) { self.stop(route.id) }
            self.message = "来源窗口已关闭。"
        }
    }

    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
                            of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(
                sampleBuffer, createIfNecessary: false
              ) as? [[SCStreamFrameInfo: Any]],
              let raw = attachments.first?[.status] as? Int, let status = SCFrameStatus(rawValue: raw),
              status != .idle else { return }
        // 主队列只替换最新帧。多个输出共享一个像素缓冲，滤镜在绘制时应用。
        MainActor.assumeIsolated {
            guard let key = feeds.first(where: { $0.value === stream })?.key else { return }
            let image: CIImage?
            if status == .blank || status == .suspended || status == .stopped {
                image = nil
            } else if let buffer = sampleBuffer.imageBuffer {
                image = CIImage(cvPixelBuffer: buffer)
            } else {
                return
            }
            for route in routes.entries where route.request == key {
                windows[route.id]?.displayFrame(image)
            }
        }
    }
}

extension NSScreen {
    var streamID: CGDirectDisplayID? { deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID }
}
