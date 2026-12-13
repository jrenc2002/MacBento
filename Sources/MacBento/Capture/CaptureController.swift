/**
 * [INPUT]: 面板传入整屏目标和单次麦克风选择。RecordingMicrophone 核实权限与输入。ColorController 临时隐藏调光遮罩。
 * [OUTPUT]: CaptureController 只允许一次任务。整屏目标失效即中断。保存成功的截图仅登记文件身份，麦克风录制另查音轨。
 * [POS]: 仅主动发起的面板录制会等待授权。结束或取消时释放临时菜单并恢复窗口。音轨缺失仍保留影片。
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
        saved = nil
        do {
            target = try CaptureDisplay.target(next, from: origin, selected: display,
                                               displays: next.wholeScreen ? CaptureDisplay.current() : [])
        } catch {
            message = error.localizedDescription
            return
        }
        if target != nil {
            NotificationCenter.default.addObserver(self, selector: #selector(checkTarget),
                name: NSApplication.didChangeScreenParametersNotification, object: nil)
        }
        let plan = CapturePlan(next, delay: delay, clipboard: clipboard, hideShades: hideShades,
                               options: options, origin: origin, display: target)
        action = next
        authorizing = plan.usesMicrophone
        message = authorizing ? "正在检查麦克风权限和默认输入…" : nil
        task = Task { await self.perform(plan) }
    }

    func cancelPendingAuthorization() {
        if authorizing { stop() }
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
        if let process, process.isRunning {
            if recording { message = "正在保存录屏…" }
            // 系统工具把中断信号当作 Ctrl-C。等待它写完视频文件后再恢复窗口。
            process.interrupt()
        }
    }

    // MARK: - 只隐藏原本可见且未最小化的主窗口。用户切到别的应用后不抢焦点。
    private func perform(_ plan: CapturePlan) async {
        var hidden: NSWindow?
        var wasKey = false
        defer {
            removeStatus()
            if target != nil {
                NotificationCenter.default.removeObserver(self,
                    name: NSApplication.didChangeScreenParametersNotification, object: nil)
                target = nil
            }
            if targetChanged {
                message = saved == nil ? CaptureError.displayChanged.localizedDescription
                    : "整屏目标变化，已中断采集。" + (message ?? "")
                targetChanged = false
            }
            process = nil
            picker = nil
            recording = false
            verifying = false
            authorizing = false
            action = nil
            task = nil
            if let hidden, hidden === Self.controlWindow, !hidden.isVisible {
                if wasKey && NSApp.isActive { hidden.makeKeyAndOrderFront(nil) }
                else { hidden.orderBack(nil) }
            }
        }
        do {
            try Task.checkCancellation()
            let microphone = try await RecordingMicrophone.system.authorize(for: plan)
            try Task.checkCancellation()
            authorizing = false
            message = nil
            if let window = Self.controlWindow, window.isVisible, !window.isMiniaturized {
                guard window.attachedSheet == nil, !window.styleMask.contains(.fullScreen) else {
                    throw CaptureError.fullScreen
                }
                hidden = window
                wasKey = window.isKeyWindow
                window.orderOut(nil)
            }
            var area: CGRect?
            if plan.action == .recordArea {
                let selection = RecordingSelection()
                picker = selection
                guard let rect = await selection.choose() else { throw CancellationError() }
                area = rect
                picker = nil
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
            if plan.hideShades {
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
                if plan.usesMicrophone {
                    removeStatus()
                    recording = false
                    verifying = true
                    message = "正在核验录屏音轨…"
                    let track = await RecordingAudioTrack.inspect(file)
                    message = track.message(exitCode: code)
                } else {
                    message = code == 0 ? "已保存" : "采集意外结束。请检查文件是否完整。"
                }
            } else if Task.isCancelled {
                throw CancellationError()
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
