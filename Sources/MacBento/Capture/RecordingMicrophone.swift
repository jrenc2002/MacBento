/**
 * [INPUT]: CapturePlan 指定本次是否请求录音。AVFoundation 提供麦克风权限、默认输入及影片音轨。
 * [OUTPUT]: RecordingMicrophone 在授权后和启动前核对输入。RecordingAudioTrack 按音源提示缺轨和读取失败，不推断声音内容。
 * [POS]: 录屏的音频边界。只有本次主动勾选时才访问麦克风。设备标识只保留到录制启动。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AVFoundation
import Foundation

@MainActor
struct RecordingMicrophone {
    enum Issue: LocalizedError, Equatable {
        case unconfigured, restricted, denied, missing, changed

        var errorDescription: String? {
            switch self {
            case .unconfigured: "此版本缺少麦克风用途说明。请从完整的 MacBento 应用中录制。"
            case .restricted: "系统限制了麦克风访问。请取消勾选麦克风后再录制。"
            case .denied: "未获麦克风权限。请在“系统设置 → 隐私与安全性 → 麦克风”中允许 MacBento。"
            case .missing: "未找到默认音频输入。请在系统声音设置中选择可用的麦克风。"
            case .changed: "默认音频输入已更换。请核对麦克风后重新开始录制。"
            }
        }
    }

    let hasUsage: () -> Bool
    let status: () -> AVAuthorizationStatus
    let request: () async -> Bool
    let defaultInput: () -> String?

    static let system = RecordingMicrophone(
        hasUsage: {
            let reason = Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") as? String
            return reason?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        },
        status: { AVCaptureDevice.authorizationStatus(for: .audio) },
        request: { await AVCaptureDevice.requestAccess(for: .audio) },
        defaultInput: {
            guard let input = AVCaptureDevice.default(for: .audio), input.isConnected else { return nil }
            return input.uniqueID
        }
    )

    func authorize(for plan: CapturePlan) async throws -> String? {
        guard plan.usesMicrophone else { return nil }
        try Task.checkCancellation()
        guard hasUsage() else { throw Issue.unconfigured }
        if status() == .notDetermined {
            let granted = await request()
            // 系统授权框由 macOS 持有。取消录制后迟到的授权结果不能重新启动任务。
            try Task.checkCancellation()
            guard granted else { throw Issue.denied }
        }
        return try currentInput()
    }

    func verify(_ input: String) throws {
        guard try currentInput() == input else { throw Issue.changed }
    }

    private func currentInput() throws -> String {
        switch status() {
        case .authorized: break
        case .restricted: throw Issue.restricted
        default: throw Issue.denied
        }
        guard let input = defaultInput(), !input.isEmpty else { throw Issue.missing }
        return input
    }
}

enum RecordingAudioTrack: Equatable, Sendable {
    case present, missing, unreadable

    static func inspect(_ file: URL) async -> Self {
        // 手动停止会取消录制任务。单独读取已封装的影片，避免连带取消音轨核验。
        await Task.detached(priority: .utility) {
            await check {
                let tracks = try await AVURLAsset(url: file).loadTracks(withMediaType: .audio)
                return !tracks.isEmpty
            }
        }.value
    }

    static func check(_ read: () async throws -> Bool) async -> Self {
        do { return try await read() ? .present : .missing }
        catch { return .unreadable }
    }

    func message(exitCode: Int32, systemAudio: Bool = false) -> String {
        let status = exitCode == 0 ? "已保存。" : "录制意外结束，已保留文件。请检查文件是否完整。"
        switch self {
        case .present: return status + "已找到音轨。"
        case .missing:
            return status + (systemAudio ? "未找到音轨。请检查系统声音录制权限。"
                                        : "未找到音轨。请检查麦克风权限和默认输入。")
        case .unreadable: return status + "无法读取音轨。请播放影片核对声音。"
        }
    }
}
