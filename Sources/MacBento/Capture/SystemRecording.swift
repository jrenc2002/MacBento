/**
 * [INPUT]: SystemRecordingPlan 锁定单屏画面、画质上限与两项可选音源。ScreenCaptureKit 写 MOV 并分别报告流和文件事件。
 * [OUTPUT]: SystemRecording 在系统确认录制后开始计时。停止后等文件封装，再向 CaptureController 交付结果。
 * [POS]: 单次录屏的设备边界。只有正在采集时持有流、输出和一个定时任务，不接收或缓存媒体样本。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
#if compiler(>=6.0)
import AVFoundation
import ScreenCaptureKit

@available(macOS 15, *)
@MainActor
final class SystemRecording: NSObject, SCStreamDelegate, SCRecordingOutputDelegate {
    private static let callbackTimeout = 15
    private var stream: SCStream?
    private var output: SCRecordingOutput?
    private var state = SystemRecordingState()
    private var streamReady = false
    private var result: CheckedContinuation<Int32, Never>?
    private var timer: Task<Void, Never>?
    private let plan: SystemRecordingPlan
    private let started: () -> Void
    private let saving: () -> Void

    init(plan: SystemRecordingPlan, started: @escaping () -> Void, saving: @escaping () -> Void) {
        self.plan = plan
        self.started = started
        self.saving = saving
    }

    // MARK: - 创建流之前已经完成授权与选区。等待系统枚举返回后再核对显示器与已授权的默认输入。
    func run(file: URL, microphone: String?, ready: () -> Void) async throws -> Int32 {
        let filter: SCContentFilter
        do {
            filter = try await plan.region.contentFilter()
        } catch {
            try Task.checkCancellation()
            if let issue = error as? ScreenRegion.Issue { throw issue }
            throw CGPreflightScreenCaptureAccess() ? SystemRecordingPlan.Issue.start : ScreenRegion.Issue.permission
        }
        try Task.checkCancellation()
        let config = try plan.configuration(scale: CGFloat(filter.pointPixelScale), microphone: microphone)
        let recording = SCRecordingOutputConfiguration()
        guard recording.availableOutputFileTypes.contains(.mov) else { throw SystemRecordingPlan.Issue.format }
        recording.outputURL = file
        recording.outputFileType = .mov
        if recording.availableVideoCodecTypes.contains(.hevc) {
            recording.videoCodecType = .hevc
        } else if !recording.availableVideoCodecTypes.contains(.h264) {
            throw SystemRecordingPlan.Issue.format
        }
        let source = SCStream(filter: filter, configuration: config, delegate: self)
        let sink = SCRecordingOutput(configuration: recording, delegate: self)
        if let microphone { try RecordingMicrophone.system.verify(microphone) }
        guard plan.region.display.available(in: CaptureDisplay.current()) else { throw ScreenRegion.Issue.changed }
        guard !FileManager.default.fileExists(atPath: file.path) else { throw CaptureError.directory }
        try Task.checkCancellation()
        do { try source.addRecordingOutput(sink) }
        catch { throw SystemRecordingPlan.Issue.start }
        stream = source
        output = sink
        return await withCheckedContinuation { completion in
            result = completion
            ready()
            armTimer(seconds: Self.callbackTimeout)
            Task { @MainActor [weak self] in
                guard self?.state.stopping == false else { self?.receive(.startFailed); return }
                do { try await source.startCapture() }
                catch { self?.receive(.startFailed); return }
                // 录制开始可能晚于取消。此时也要停止系统刚启用的流。
                guard let self, self.result != nil else {
                    try? await source.stopCapture()
                    return
                }
                self.streamReady = true
                if self.state.stopping { self.stopStream() }
            }
        }
    }

    func stop() {
        if result != nil { receive(.stop) }
    }

    private func armTimer(seconds: Int) {
        timer?.cancel()
        timer = nil
        guard seconds > 0 else { return }
        timer = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) }
            catch { return }
            self?.receive(.timeout)
        }
    }

    private func stopStream() {
        stream?.stopCapture { [weak self] error in
            Task { @MainActor in self?.receive(.stopped(error == nil)) }
        }
    }

    private func receive(_ event: SystemRecordingState.Event) {
        guard let result else { return }
        for effect in state.receive(event) {
            switch effect {
            case .showRecording:
                armTimer(seconds: plan.duration)
                started()
            case .stopStream, .waitForFile:
                armTimer(seconds: Self.callbackTimeout)
                saving()
                if effect == .stopStream && streamReady { stopStream() }
            case .complete(let code):
                armTimer(seconds: 0)
                self.result = nil
                if code != 0, let stream {
                    if let output { try? stream.removeRecordingOutput(output) }
                    stream.stopCapture(completionHandler: nil)
                }
                output = nil
                stream = nil
                result.resume(returning: code)
            }
        }
    }

    // MARK: - 框架不保证回调队列。仅传递事件，不让输出对象跨线程进入控制器。
    nonisolated func recordingOutputDidStartRecording(_ recordingOutput: SCRecordingOutput) {
        Task { @MainActor in self.receive(.began) }
    }

    nonisolated func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        Task { @MainActor in self.receive(.finalized(true)) }
    }

    nonisolated func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        Task { @MainActor in self.receive(.finalized(false)) }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor in self.receive(.stopped(false)) }
    }
}
#endif
