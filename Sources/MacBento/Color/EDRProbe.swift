/**
 * [INPUT]: AdvancedDisplayAPI 定位桌面。DisplayInfo 固定身份和模式。NSScreen 提供余量，WindowVisibility 报告窗口状态。
 * [OUTPUT]: EDRProbe 在用户点击后显示三秒检测亮点，展示系统读数与本次采样峰值。
 * [POS]: Color 的单次检测。离页、失焦、休眠或目标变化时撤销 EDRSurface，不修改显示设置。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

// --- 设备编号会复用。每份样本都必须属于同一台屏幕的同一显示模式。 ---
struct EDRProbeTarget: Equatable {
    let id: CGDirectDisplayID
    let uuid: String
    let mode: DisplayMode

    init(_ display: DisplayInfo) {
        id = display.id
        uuid = display.uuid
        mode = display.current
    }

    func accepts(id: CGDirectDisplayID, uuid: String?, mode: DisplayMode?,
                 online: Bool, active: Bool, awake: Bool, independent: Bool) -> Bool {
        online && active && awake && independent &&
        self.id == id && self.uuid == uuid && self.mode == mode
    }
}

struct EDRProbeReadings {
    static let duration = Duration.seconds(3)
    private(set) var current: CGFloat?
    private(set) var peak: CGFloat?

    mutating func record(_ value: CGFloat, elapsed: Duration) {
        guard elapsed >= .zero, elapsed < Self.duration, value.isFinite, value >= 1 else { return }
        current = value
        peak = max(peak ?? value, value)
    }
}

@MainActor
struct EDRProbe: View {
    let display: DisplayInfo
    @State private var surface: EDRSurface?
    @State private var sampling: Task<Void, Never>?
    @State private var readings = EDRProbeReadings()
    @State private var message: String?

    private var target: EDRProbeTarget { EDRProbeTarget(display) }

    var body: some View {
        Section {
            LabeledContent {
                if surface != nil {
                    Button("取消检测") { cancel() }
                } else {
                    Button("检测 3 秒") { start() }
                }
            } label: {
                Text("检测 HDR 余量")
                Text("开始后，目标屏幕左下角会出现一个 2 × 2 像素的亮点。")
            }
            .background(WindowVisibility { visible in
                if !visible { cancel() }
            })
            if let current = readings.current, surface != nil {
                LabeledContent("当前余量", value: multiple(current))
            }
            if let peak = readings.peak {
                LabeledContent("本次采样峰值", value: multiple(peak))
            }
            if let message {
                Text(message).foregroundStyle(.secondary)
            }
        } header: {
            Text("动态范围检测")
        } footer: {
            Text("倍数来自系统报告的高光上限，1 倍代表标准白色。检测不修改显示设置。")
        }
        .onChange(of: target) { reset() }
        .onDisappear { reset() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)) { _ in
            cancel()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidSleepNotification)) { _ in
            cancel()
        }
    }

    private func multiple(_ value: CGFloat) -> String {
        String(format: "%.2f 倍", Double(value))
    }

    // --- 系统分配的可用余量会变。每次采样重新匹配 NSScreen，不缓存显示器对象的读数。 ---
    private func screen() -> (NSScreen, CGDisplayMode)? {
        let id = target.id
        guard NSApp.isActive, let panel = AdvancedDisplayAPI.screen(id), let mode = CGDisplayCopyDisplayMode(id),
              target.accepts(id: id, uuid: DisplayCatalog.identity(id), mode: DisplayMode(mode),
                             online: DisplayCatalog.isOnline(id), active: CGDisplayIsActive(id) == 1,
                             awake: CGDisplayIsAsleep(id) == 0, independent: CGDisplayIsInMirrorSet(id) == 0)
        else { return nil }
        return (panel, mode)
    }

    private func start() {
        guard surface == nil else { return }
        reset()
        guard let (panel, original) = screen() else {
            message = "请确认显示器已唤醒并独立显示，再重试。"
            return
        }
        let frame = panel.frame
        let scale = panel.backingScaleFactor
        do {
            surface = try EDRSurface(screen: panel)
        } catch {
            message = error.localizedDescription
            return
        }
        let start = ContinuousClock.now
        let deadline = start.advanced(by: EDRProbeReadings.duration)
        sampling = Task { @MainActor in
            while !Task.isCancelled {
                guard let (panel, mode) = screen(),
                      mode.ioDisplayModeID == original.ioDisplayModeID, mode.ioFlags == original.ioFlags,
                      panel.frame == frame, panel.backingScaleFactor == scale,
                      panel.maximumPotentialExtendedDynamicRangeColorComponentValue > 1 else {
                    cancel()
                    message = "显示器状态已改变，检测已停止。"
                    return
                }
                let now = ContinuousClock.now
                guard now < deadline else {
                    finish()
                    if readings.peak == nil { message = "系统没有返回有效余量。" }
                    if readings.peak == 1 { message = "本次检测没有观察到超过标准白色的余量。" }
                    return
                }
                readings.record(panel.maximumExtendedDynamicRangeColorComponentValue, elapsed: start.duration(to: now))
                let next = min(deadline, now.advanced(by: .milliseconds(125)))
                do { try await Task.sleep(until: next, clock: .continuous) }
                catch { return }
            }
        }
    }

    private func finish() {
        sampling?.cancel()
        sampling = nil
        surface?.close()
        surface = nil
    }

    private func cancel() {
        if surface != nil { reset() }
    }

    private func reset() {
        finish()
        readings = EDRProbeReadings()
        message = nil
    }
}
