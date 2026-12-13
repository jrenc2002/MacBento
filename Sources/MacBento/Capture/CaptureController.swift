/**
 * [INPUT]: ScreenRegionIO 读取框选单帧。面板选择整屏目标、本次画质和音源。RecordingMicrophone 核实默认输入。ColorController 临时隐藏调光遮罩。
 * [OUTPUT]: CaptureController 让识别、截屏与录屏互斥。系统声音与自定画质交给 SystemRecording。录制目标失效时中断。录音结束后核查音轨。
 * [POS]: 录制时仅请求所需权限。退出时等待本进程的影片封装。结束后释放菜单并恢复窗口，音轨缺失仍保留影片。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import Combine

@MainActor
final class CaptureController: NSObject, ObservableObject {
    static let shared = CaptureController()
    static weak var controlWindow: NSWindow?

    @Published var options = CaptureOptions.load(UserDefaults.standard.dictionary(forKey: "capture.options")) {
        didSet { UserDefaults.standard.set(options.dictionary, forKey: "capture.options") }
    }
    @Published var clipboard = UserDefaults.standard.bool(forKey: "capture.clipboard") {
        didSet { UserDefaults.standard.set(clipboard, forKey: "capture.clipboard") }
    }
    @Published var hideShades = UserDefaults.standard.bool(forKey: "capture.hideShades") {
        didSet { UserDefaults.standard.set(hideShades, forKey: "capture.hideShades") }
    }
    @Published var delay = UserDefaults.standard.integer(forKey: "capture.delay") {
        didSet { UserDefaults.standard.set(delay, forKey: "capture.delay") }
    }
    @Published private(set) var action: CaptureAction?
    @Published private(set) var message: String?
    @Published private(set) var saved: URL?
    @Published private(set) var recording = false
    @Published private(set) var verifying = false
    private(set) var target: CaptureDisplay?
    private var targetChanged = false
    private var authorizing = false
    private var task: Task<Void, Never>?
    private var process: Process?
    private var picker: RecordingSelection?
    private var status: NSStatusItem?
    private static weak var writer: CaptureController?
    private var stopSystemRecording: (() -> Void)?
    private var replyAfterSave: (() -> Void)?

    private override init() {
        super.init()
        if !CapturePlan.delays.contains(delay) { delay = 0 }
        NotificationCenter.default.addObserver(self, selector: #selector(stop),
                                               name: NSApplication.willTerminateNotification, object: nil)
    }

    func run(_ next: CaptureAction, from origin: CapturePlan.Origin = .quick, display: CaptureDisplay? = nil) {
        if let action {
            if origin == .quick, action == next { stop() }
            return
        }
        guard picker == nil else { return }
        saved = nil
        do {
            target = try CaptureDisplay.target(next, from: origin, selected: display,
                                               displays: next.wholeScreen ? CaptureDisplay.current() : [])
        } catch {
            message = error.localizedDescription
            return
        }
        if target != nil { observeTarget() }
        let plan = CapturePlan(next, delay: delay, clipboard: clipboard, hideShades: hideShades,
                               options: options, origin: origin, display: target)
        action = next
        authorizing = plan.usesMicrophone || plan.usesStreamRecording
        message = authorizing ? "正在检查本次录屏的权限…" : nil
        task = Task { await self.perform(plan) }
    }

    func cancelPendingAuthorization() {
        if authorizing { stop() }
    }

    // 仅本进程的录制输出需要延迟退出。未打开过采集工具时不初始化单例。
    static func prepareForTermination(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let writer else { return .terminateNow }
        writer.replyAfterSave = { sender.reply(toApplicationShouldTerminate: true) }
        writer.stop()
        return .terminateLater
    }

    private func observeTarget() {
        NotificationCenter.default.addObserver(self, selector: #selector(checkTarget),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    @objc private func checkTarget() {
        guard let target, !verifying, task?.isCancelled == false, process?.isRunning != false,
              !target.available(in: CaptureDisplay.current()) else { return }
        targetChanged = true
        stop()
    }

    @objc func stop() {
        guard action != nil, !verifying, task?.isCancelled == false else { return }
        task?.cancel()
        if authorizing { message = "已取消录制。请关闭系统授权提示。" }
        picker?.cancel()
        stopSystemRecording?()
        if let process, process.isRunning {
            if recording { message = "正在保存录屏…" }
            // 系统工具把中断信号当作 Ctrl-C。等待它写完视频文件后再恢复窗口。
            process.interrupt()
        }
    }

    // MARK: - 只隐藏原本可见且未最小化的主窗口。用户切到别的应用后不抢焦点。
    private func hideWindow() throws -> () -> Void {
        guard let window = Self.controlWindow, window.isVisible, !window.isMiniaturized else { return {} }
        guard window.attachedSheet == nil, !window.styleMask.contains(.fullScreen) else {
            throw CaptureError.fullScreen
        }
        let wasKey = window.isKeyWindow
        window.orderOut(nil)
        return {
            guard window === Self.controlWindow, !window.isVisible else { return }
            if wasKey && NSApp.isActive { window.makeKeyAndOrderFront(nil) }
            else { window.orderBack(nil) }
        }
    }

    // MARK: - 识别页拥有异步任务。持有选框直到交付单帧，不借用截屏的保存选项。
    func scanRegion(using io: ScreenRegionIO) async throws -> CGImage {
        try Task.checkCancellation()
        guard action == nil, picker == nil else { throw ScreenRegion.Issue.busy }
        let selection = RecordingSelection()
        picker = selection
        defer { picker = nil }
        guard io.authorize() else { throw ScreenRegion.Issue.permission }
        try Task.checkCancellation()
        let restore = try hideWindow()
        defer { restore() }
        let initial = io.displays()
        let area = await withTaskCancellationHandler {
            await io.choose(selection)
        } onCancel: {
            Task { @MainActor in selection.cancel() }
        }
        try Task.checkCancellation()
        guard let area else { throw CancellationError() }
        let region = try ScreenRegion(area: area, displays: initial)
        guard region.display.available(in: io.displays()) else { throw ScreenRegion.Issue.changed }
        let image = try await io.read(region)
        try Task.checkCancellation()
        guard region.display.available(in: io.displays()) else { throw ScreenRegion.Issue.changed }
        return image
    }

    private func perform(_ plan: CapturePlan) async {
        var restore: (() -> Void)?
        defer {
            removeStatus()
            if target != nil {
                NotificationCenter.default.removeObserver(self,
                    name: NSApplication.didChangeScreenParametersNotification, object: nil)
                target = nil
            }
            if targetChanged {
                let issue: Error = plan.action == .recordArea ? ScreenRegion.Issue.changed : CaptureError.displayChanged
                message = saved == nil ? issue.localizedDescription : "目标屏幕变化，已中断采集。" + (message ?? "")
                targetChanged = false
            }
            process = nil
            picker = nil
            recording = false
            verifying = false
            authorizing = false
            action = nil
            task = nil
            if let reply = replyAfterSave {
                replyAfterSave = nil
                reply()
            } else {
                restore?()
            }
        }
        do {
            try Task.checkCancellation()
            try plan.authorizeStreamRecording(available: CapturePlan.supportsStreamRecording,
                                              request: ScreenRegionIO.system.authorize)
            let microphone = try await RecordingMicrophone.system.authorize(for: plan)
            try Task.checkCancellation()
            authorizing = false
            message = nil
            restore = try hideWindow()
            var area: CGRect?
            let initial = plan.usesStreamRecording ? CaptureDisplay.current() : []
            if plan.action == .recordArea {
                let selection = RecordingSelection()
                picker = selection
                guard let rect = await selection.choose() else { throw CancellationError() }
                area = rect
                picker = nil
            }
            let video = plan.usesStreamRecording ? try SystemRecordingPlan(plan, area: area, displays: initial) : nil
            if let video, target == nil {
                target = video.region.display
                observeTarget()
                guard video.region.display.available(in: CaptureDisplay.current()) else { throw ScreenRegion.Issue.changed }
            }
            if plan.delay > 0 {
                for remaining in (1...plan.delay).reversed() {
                    try Task.checkCancellation()
                    showStatus("\(remaining) 秒 · 取消")
                    try await Task.sleep(for: .seconds(1))
                }
                removeStatus()
            }
            try Task.checkCancellation()
            let file = try output(for: plan)
            let code: Int32
            if let video {
                guard let file else { throw CaptureError.directory }
                code = try await launchSystemRecording(video, file: file, microphone: microphone)
                guard replyAfterSave == nil else { return }
            } else if plan.hideShades {
                code = try await ColorController.shared.withHiddenShades {
                    try await launch(plan, file: file, area: area)
                }
            } else {
                code = try await launch(plan, file: file, area: area, microphone: microphone)
            }
            if let file, let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0 {
                saved = file
                if plan.directory == .picturesDirectory {
                    PinnedCaptures.shared.remember(file, plan: plan, exitCode: code, cancelled: Task.isCancelled)
                }
                if plan.usesMicrophone || plan.usesSystemAudio {
                    removeStatus()
                    recording = false
                    verifying = true
                    message = "正在核验录屏音轨…"
                    let track = await RecordingAudioTrack.inspect(file)
                    message = track.message(exitCode: code, systemAudio: plan.usesSystemAudio)
                } else {
                    message = code == 0 ? "已保存" : "采集意外结束。请检查文件是否完整。"
                }
            } else if Task.isCancelled {
                throw CancellationError()
            } else if plan.usesStreamRecording {
                throw SystemRecordingPlan.Issue.start
            } else if code != 0 || file != nil {
                throw CaptureError.interrupted
            } else if plan.clipboard {
                message = "已请求将截图拷贝到剪贴板。"
            }
        } catch is CancellationError {
            message = "已取消"
        } catch {
            message = error.localizedDescription
        }
    }

    private func launchSystemRecording(_ plan: SystemRecordingPlan, file: URL, microphone: String?) async throws -> Int32 {
        #if compiler(>=6.0)
        if #available(macOS 15, *) {
            showStatus("准备录屏 · 取消")
            try await Task.sleep(for: .milliseconds(200))
            let native = SystemRecording(plan: plan, started: { [weak self] in
                self?.recording = true
                self?.showStatus(plan.statusTitle)
            }, saving: { [weak self] in
                self?.recording = false
                self?.verifying = true
                self?.message = "正在保存录屏…"
                self?.removeStatus()
            })
            defer {
                Self.writer = nil
                stopSystemRecording = nil
            }
            return try await native.run(file: file, microphone: microphone) {
                Self.writer = self
                stopSystemRecording = { native.stop() }
            }
        }
        #endif
        throw SystemRecordingPlan.Issue.unsupported
    }

    private func output(for plan: CapturePlan) throws -> URL? {
        guard let directory = plan.directory else { return nil }
        let manager = FileManager.default
        guard let base = manager.urls(for: directory, in: .userDomainMask).first else {
            throw CaptureError.directory
        }
        let folder = base.appendingPathComponent("MacBento", isDirectory: true)
        do {
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            return try plan.newFile(in: folder)
        } catch { throw CaptureError.directory }
    }

    // MARK: - 独立进程只接收系统工具所需环境。保留输入管道，避免录屏启动即读到文件末尾。
    private func launch(_ plan: CapturePlan, file: URL?, area: CGRect?, microphone: String? = nil) async throws -> Int32 {
        // 等待菜单、选框、主窗口及可选的调光遮罩退出画面。
        try await Task.sleep(for: .milliseconds(200))
        try Task.checkCancellation()
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        child.environment = ["HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
                             "TMPDIR": NSTemporaryDirectory()]
        child.standardInput = Pipe()
        child.standardOutput = FileHandle.nullDevice
        child.standardError = FileHandle.nullDevice
        // 框选和倒计时期间设备可以变化。隐藏遮罩后再核实本次采集的输入和桌面。
        if let microphone { try RecordingMicrophone.system.verify(microphone) }
        child.arguments = try plan.arguments(file: file, area: area,
                                             displays: plan.display == nil ? [] : CaptureDisplay.current())
        try Task.checkCancellation()
        return try await withCheckedThrowingContinuation { result in
            child.terminationHandler = { process in result.resume(returning: process.terminationStatus) }
            do {
                try child.run()
                process = child
                if plan.action.recording {
                    recording = true
                    showStatus(microphone == nil ? "◉ 停止录屏" : "◉ 麦克风 · 停止录屏")
                }
            } catch {
                child.terminationHandler = nil
                result.resume(throwing: CaptureError.unavailable)
            }
        }
    }

    private func showStatus(_ label: String) {
        let item = status ?? NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = label
        item.button?.target = self
        item.button?.action = #selector(stop)
        status = item
    }

    private func removeStatus() {
        if let status { NSStatusBar.system.removeStatusItem(status) }
        status = nil
    }
}
