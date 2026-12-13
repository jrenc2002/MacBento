/**
 * [INPUT]: RecordingSelection 返回全局点坐标。CaptureDisplay 核实桌面身份。ScreenCaptureKit 提供单帧采集。
 * [OUTPUT]: ScreenRegion 为单帧和录屏提供单屏局部矩形、复核过的过滤器和像素上限。ScreenRegionIO 只返回单帧。
 * [POS]: 两条按需采集路径共用坐标和身份校验。文字与二维码识别始终关闭录音，不写文件或剪贴板。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import ScreenCaptureKit

struct ScreenRegion {
    enum Issue: LocalizedError, Equatable {
        case busy, permission, changed, capture

        var errorDescription: String? {
            switch self {
            case .busy: "已有采集任务。请在结束后再框选屏幕。"
            case .permission: "请在“系统设置 → 隐私与安全性”中允许 MacBento 录制屏幕，再重新打开应用。"
            case .changed: "显示器或选区已变化，请重新框选。"
            case .capture: "无法读取选区。请检查屏幕录制权限后重试。"
            }
        }
    }

    let display: CaptureDisplay
    let local: CGRect

    init(area: CGRect, displays: [CaptureDisplay]) throws {
        guard CapturePlan.canCapture(area),
              let match = displays.first(where: { $0.frame.contains(area) }),
              match.available(in: displays) else { throw Issue.changed }
        display = match
        local = area.offsetBy(dx: -match.frame.minX, dy: -match.frame.minY)
    }

    // MARK: - 在请求单帧前限制输出像素，避免为小选区解码整块高分屏。
    static let maxSide = 4096
    static let maxPixels = 10_000_000

    func configuration(scale: CGFloat) throws -> SCStreamConfiguration {
        guard scale.isFinite, scale > 0 else { throw Issue.changed }
        let limit = min(scale, CGFloat(Self.maxSide) / max(local.width, local.height),
                        sqrt(CGFloat(Self.maxPixels) / (local.width * local.height)))
        let config = SCStreamConfiguration()
        config.width = Int(floor(local.width * limit))
        config.height = Int(floor(local.height * limit))
        guard config.width > 0, config.height > 0 else { throw Issue.changed }
        config.sourceRect = local
        config.showsCursor = false
        config.capturesAudio = false
        config.scalesToFit = true
        config.preservesAspectRatio = true
        return config
    }

    @MainActor func contentFilter() async throws -> SCContentFilter {
        let list = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        try Task.checkCancellation()
        guard let source = list.displays.first(where: { $0.displayID == display.id }),
              source.frame == display.frame, display.available(in: CaptureDisplay.current()) else {
            throw Issue.changed
        }
        return SCContentFilter(display: source, excludingWindows: [])
    }

    @MainActor func image() async throws -> CGImage {
        do {
            let filter = try await contentFilter()
            let config = try configuration(scale: CGFloat(filter.pointPixelScale))
            let output = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            guard output.width == config.width, output.height == config.height else { throw Issue.capture }
            return output
        } catch let error as Issue {
            throw error
        } catch {
            try Task.checkCancellation()
            throw CGPreflightScreenCaptureAccess() ? Issue.capture : Issue.permission
        }
    }
}

@MainActor
struct ScreenRegionIO {
    let authorize: () -> Bool
    let displays: () -> [CaptureDisplay]
    let choose: (RecordingSelection) async -> CGRect?
    let read: (ScreenRegion) async throws -> CGImage

    static let system = ScreenRegionIO(
        authorize: { CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() },
        displays: { CaptureDisplay.current() },
        choose: { await $0.choose(hint: "拖出识别区域 · 松开后识别 · Esc 取消") },
        read: { area in
            try await Task.sleep(for: .milliseconds(200))
            return try await area.image()
        }
    )
}
