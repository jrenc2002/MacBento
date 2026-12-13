/**
 * [INPUT]: CapturePlan 锁定本次音源和选项。ScreenRegion 依据点击整屏或框选时的桌面身份裁剪画面。
 * [OUTPUT]: SystemRecordingPlan 为系统声音录屏生成限时、音源与视频配置。仅在明确勾选时接收已核实的麦克风编号。
 * [POS]: 将面板决策与真实采集分开。沿用识别的单屏边界和像素上限，不读取屏幕或申请权限。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import ScreenCaptureKit

extension CapturePlan {
    static var supportsSystemAudio: Bool {
        #if compiler(>=6.0)
        if #available(macOS 15, *) { return true }
        #endif
        return false
    }

    func authorizeSystemAudio(available: Bool, request: () -> Bool) throws {
        guard usesSystemAudio else { return }
        try Task.checkCancellation()
        guard available else { throw SystemRecordingPlan.Issue.unsupported }
        guard request() else { throw ScreenRegion.Issue.permission }
        try Task.checkCancellation()
    }
}

struct SystemRecordingPlan {
    enum Issue: String, LocalizedError {
        case unsupported = "录入系统声音需要 macOS 15 或更高版本及支持该功能的 MacBento。"
        case format = "当前设备不支持所需的 MOV 录屏格式。"
        case start = "无法启动带系统声音的录屏。请检查屏幕与系统录音权限和保存目录。"

        var errorDescription: String? { rawValue }
    }

    let region: ScreenRegion
    let duration: Int
    private let showClicks: Bool
    private let usesMicrophone: Bool

    init(_ plan: CapturePlan, area: CGRect?, displays: [CaptureDisplay]) throws {
        guard plan.usesSystemAudio else { throw CaptureError.unavailable }
        switch plan.action {
        case .recordScreen:
            guard area == nil, let display = plan.display, display.available(in: displays)
            else { throw CaptureError.displayChanged }
            region = try ScreenRegion(area: display.frame, displays: displays)
        case .recordArea:
            guard let area else { throw CaptureError.selection }
            region = try ScreenRegion(area: area, displays: displays)
        default:
            throw CaptureError.unavailable
        }
        duration = plan.options.duration
        showClicks = plan.options.showClicks
        usesMicrophone = plan.usesMicrophone
    }

    #if compiler(>=6.0)
    @available(macOS 15, *)
    func configuration(scale: CGFloat, microphone: String?) throws -> SCStreamConfiguration {
        guard usesMicrophone == (microphone != nil), microphone?.isEmpty != true else {
            throw RecordingMicrophone.Issue.changed
        }
        let config = try region.configuration(scale: scale)
        // 仅向下取整输出画布，不放大源选区。点击标记要求 BGRA，其余用双平面减少帧缓存。
        config.width -= config.width % 2
        config.height -= config.height % 2
        guard config.width >= 16, config.height >= 16 else { throw CaptureError.selection }
        config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        config.queueDepth = 3
        config.pixelFormat = showClicks ? kCVPixelFormatType_32BGRA : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        config.showsCursor = true
        config.showMouseClicks = showClicks
        config.capturesAudio = true
        config.captureMicrophone = usesMicrophone
        if let microphone { config.microphoneCaptureDeviceID = microphone }
        return config
    }
    #endif
}

// MARK: - 流停止和文件封装是独立回调。只在两者均完成后交给音轨核验，忽略迟到的重复事件。
struct SystemRecordingState {
    enum Event {
        case began, stop, timeout, startFailed, stopped(Bool), finalized(Bool)
    }
    enum Effect: Equatable {
        case showRecording, stopStream, waitForFile, complete(Int32)
    }

    private(set) var stopping = false
    private var began = false
    private var streamStopped = false
    private var fileFinished = false
    private var failed = false
    private var completed = false

    mutating func receive(_ event: Event) -> [Effect] {
        guard !completed else { return [] }
        switch event {
        case .began:
            guard !stopping, !began else { return [] }
            began = true
            return [.showRecording]
        case .stop:
            guard !stopping else { return [] }
            stopping = true
            return [.stopStream]
        case .timeout:
            if stopping { return complete(1) }
            // 启动超时算作失败。开始录制后的时限则与手动停止等效。
            if !began { failed = true }
            return receive(.stop)
        case .startFailed:
            return complete(1)
        case .stopped(let success):
            guard !streamStopped else { return [] }
            streamStopped = true
            failed = failed || !success || !stopping
            if !stopping {
                stopping = true
                return [.waitForFile]
            }
        case .finalized(let success):
            guard !fileFinished else { return [] }
            fileFinished = true
            failed = failed || !success || !stopping
            if !stopping { return receive(.stop) }
        }
        return streamStopped && fileFinished ? complete(failed || !began ? 1 : 0) : []
    }

    private mutating func complete(_ code: Int32) -> [Effect] {
        completed = true
        return [.complete(code)]
    }
}
