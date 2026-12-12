/**
 * [INPUT]: 接收用户选择的来源和目标，以 ScreenCaptureKit 取得无音频视频帧
 * [OUTPUT]: StreamSession 提供来源列表、播放状态、启动和停止操作
 * [POS]: 会话独立于设置页存活，窗口关闭、屏幕移除与系统中止共用清理路径
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import CoreImage
import ScreenCaptureKit

@MainActor
final class StreamSession: NSObject, ObservableObject, NSWindowDelegate, SCStreamDelegate, SCStreamOutput {
    static let shared = StreamSession()

    enum Source: Hashable {
        case screen(CGDirectDisplayID)
        case window(CGWindowID)
    }

    struct Item: Identifiable {
        let id: Source
        let title: String
    }

    @Published private(set) var items: [Item] = []
    @Published private(set) var targets: [NSScreen] = []
    @Published private(set) var busy = false
    @Published private(set) var playing = false
    @Published private(set) var needsPermission = false
    @Published var message: String?
    @Published var source: Source? {
        didSet {
            if let target, source == .screen(target) { self.target = nil }
        }
    }
    @Published var target: CGDirectDisplayID?
    @Published var fps: Int32 = 30
    @Published var maxSide = 1920
    @Published var cursor = true
    @Published var style = StreamImage() {
        didSet { window?.style = style }
    }

    private var content: SCShareableContent?
    private var stream: SCStream?
    private var window: StreamWindow?

    private override init() {
        super.init()
        targets = NSScreen.screens
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
    }

    @objc private func screensChanged() {
        targets = NSScreen.screens
        if let id = target {
            if let screen = targets.first(where: { $0.streamID == id }) {
                window?.setFrame(screen.frame, display: true)
            } else {
                stop()
                target = nil
                message = "目标屏幕已断开。"
            }
        }
        if case let .screen(id) = source, !targets.contains(where: { $0.streamID == id }) {
            stop()
            source = nil
            message = "来源屏幕已断开。请刷新列表。"
        }
        items.removeAll { item in
            if case let .screen(id) = item.id { return !targets.contains { $0.streamID == id } }
            return false
        }
    }

    // MARK: - 点击读取后才调用系统接口。列表和帧仅保存在内存中。

    func refresh() async {
        guard !playing, !busy else { return }
        busy = true
        defer { busy = false }
        message = nil
        needsPermission = false
        do {
            let list = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            content = list
            let screens: [Item] = list.displays.map { display in
                let name = targets.first { $0.streamID == display.displayID }?.localizedName ?? "显示器"
                return Item(id: .screen(display.displayID), title: "\(name) · \(display.width) × \(display.height)")
            }
            let windows: [Item] = list.windows.compactMap { win in
                guard win.windowLayer == 0, !win.frame.isEmpty, let app = win.owningApplication,
                      app.processID != ProcessInfo.processInfo.processIdentifier else { return nil }
                let title = win.title.flatMap { $0.isEmpty ? nil : $0 } ?? "窗口 \(win.windowID)"
                return Item(id: .window(win.windowID), title: "\(app.applicationName) · \(title)")
            }
            items = screens + windows.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            if !items.contains(where: { $0.id == source }) { source = items.first?.id }
            if items.isEmpty { message = "未找到可用的屏幕或窗口。" }
        } catch {
            content = nil
            items = []
            source = nil
            needsPermission = !CGPreflightScreenCaptureAccess()
            message = needsPermission ? "请在系统设置中允许屏幕录制，再重新打开应用。" : error.localizedDescription
        }
    }

    private func filter() -> SCContentFilter? {
        guard let content, let source else { return nil }
        switch source {
        case let .screen(id):
            let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
            guard !own.isEmpty, let display = content.displays.first(where: { $0.displayID == id })
                else { return nil }
            return SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
        case let .window(id):
            guard let win = content.windows.first(where: { $0.windowID == id }) else { return nil }
            return SCContentFilter(desktopIndependentWindow: win)
        }
    }

    private func configuration(_ filter: SCContentFilter) -> SCStreamConfiguration {
        let config = SCStreamConfiguration()
        let size = filter.contentRect.size
        let scale = min(CGFloat(filter.pointPixelScale), CGFloat(maxSide) / max(size.width, size.height))
        config.width = max(2, Int((size.width * scale).rounded()))
        config.height = max(2, Int((size.height * scale).rounded()))
        config.minimumFrameInterval = CMTime(value: 1, timescale: fps)
        config.queueDepth = 4
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.capturesAudio = false
        config.showsCursor = cursor
        config.scalesToFit = true
        config.preservesAspectRatio = true
        config.ignoreShadowsSingleWindow = true
        config.streamName = "OpenBetterDisplay · 本地串流"
        return config
    }

    // MARK: - 单一会话。停止后丢弃旧流的延迟回调。

    func start() async {
        guard !busy, stream == nil else { return }
        guard let filter = filter(), !filter.contentRect.isEmpty else {
            message = "来源不可用。请刷新列表并重新选择。"
            return
        }
        let screen = target.flatMap { id in targets.first { $0.streamID == id } }
        guard target == nil || screen != nil else {
            message = "未找到目标屏幕。"
            return
        }
        guard let output = StreamWindow(target: screen, style: style) else {
            message = "当前设备无法使用 Metal 绘图。"
            return
        }
        busy = true
        defer { busy = false }
        message = nil
        let capture = SCStream(filter: filter, configuration: configuration(filter), delegate: self)
        stream = capture
        window = output
        output.delegate = self
        do {
            try capture.addStreamOutput(self, type: .screen, sampleHandlerQueue: .main)
            try await capture.startCapture()
            guard stream === capture else {
                try? await capture.stopCapture()
                return
            }
            playing = true
            output.makeKeyAndOrderFront(nil)
        } catch {
            if stream === capture {
                finish()
                message = error.localizedDescription
            }
        }
    }

    func stop() {
        guard let capture = stream else { return }
        finish()
        capture.stopCapture { [weak self] error in
            guard let error else { return }
            Task { @MainActor in
                guard let self, self.stream == nil else { return }
                self.message = error.localizedDescription
            }
        }
    }

    private func finish() {
        try? stream?.removeStreamOutput(self, type: .screen)
        stream = nil
        playing = false
        window?.delegate = nil
        window?.displayFrame(nil)
        window?.close()
        window = nil
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
        stop()
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor in
            guard self.stream === stream else { return }
            self.finish()
            self.message = error.localizedDescription
        }
    }

    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
                            of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(
                sampleBuffer, createIfNecessary: false
              ) as? [[SCStreamFrameInfo: Any]],
              let raw = attachments.first?[.status] as? Int, let status = SCFrameStatus(rawValue: raw)
            else { return }
        // addStreamOutput 指定主队列，直接替换最新帧，避免额外排队占用显存。
        MainActor.assumeIsolated {
            guard self.stream === stream else { return }
            if status == .blank || status == .suspended || status == .stopped {
                window?.displayFrame(nil)
            } else if status != .idle, let buffer = sampleBuffer.imageBuffer {
                window?.displayFrame(CIImage(cvPixelBuffer: buffer))
            }
        }
    }
}

extension NSScreen {
    var streamID: CGDirectDisplayID? { deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID }
}
