/**
 * [INPUT]: EDRProbeTarget 锁定屏幕与模式。EDRSurface 提供亮点。ToneCurve 和 ColorSync 提供原曲线与配置。IOKit 提供低电量警告。试用期间复用铰链传感器，确认屏盖打开。
 * [OUTPUT]: XDRTrial 提供单次限时试用、停止结果与占用状态。通过 DisplayTrial 与传输色彩等显示试用互斥。颜色或配置写入前先交还色表。
 * [POS]: Color 的实验路径。只有试用期间持有亮点、计时和系统订阅。不改硬件背光，不保存增益。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import Combine
import IOKit.ps

struct XDRConditions {
    static func supported(builtIn: Bool, appleSilicon: Bool, vendor: UInt32,
                          name: String, potential: Double) -> Bool {
        builtIn && appleSilicon && vendor == 0x0610 && name.localizedCaseInsensitiveContains("XDR")
            && potential.isFinite && potential >= XDRCurve.limits.lowerBound
    }

    @MainActor static func supports(_ display: DisplayInfo) -> Bool {
        #if arch(arm64)
        let id = display.id
        guard display.builtIn, CGDisplayIsBuiltin(id) == 1, let screen = AdvancedDisplayAPI.screen(id) else { return false }
        return supported(builtIn: true, appleSilicon: true, vendor: CGDisplayVendorNumber(id),
                         name: [screen.localizedName, AdvancedDisplayAPI.panelProductName(id) ?? ""].joined(separator: " "),
                         potential: Double(screen.maximumPotentialExtendedDynamicRangeColorComponentValue))
        #else
        return false
        #endif
    }

    static func checkPower(lowPower: Bool, thermal: ProcessInfo.ThermalState,
                           warning: IOPSLowBatteryWarningLevel) throws {
        guard !lowPower, warning == kIOPSLowBatteryWarningNone,
              thermal == .nominal || thermal == .fair else { throw XDRIssue.power }
    }

    @MainActor static func checkPower() throws {
        let info = ProcessInfo.processInfo
        try checkPower(lowPower: info.isLowPowerModeEnabled, thermal: info.thermalState,
                       warning: IOPSGetBatteryWarningLevel())
    }
}

@MainActor
private struct XDRScreen {
    let target: EDRProbeTarget
    let hinge = LidSensor()
    let modeID: Int32
    let flags: UInt32
    let frame: CGRect
    let scale: CGFloat

    init(_ display: DisplayInfo) throws {
        let id = display.id
        guard let screen = AdvancedDisplayAPI.screen(id), let mode = CGDisplayCopyDisplayMode(id),
              XDRConditions.supports(display),
              LidReading.read(angle: hinge?.degrees()).closed == false else { throw XDRIssue.unavailable }
        target = EDRProbeTarget(display)
        modeID = mode.ioDisplayModeID
        flags = mode.ioFlags
        frame = screen.frame
        scale = screen.backingScaleFactor
    }

    // 还原不要求屏幕仍处于唤醒状态。改模式后，仅在原设备仍保留试用曲线时允许撤销。
    func samePanel() -> Bool {
        let id = target.id
        return DisplayCatalog.isOnline(id) && CGDisplayIsBuiltin(id) == 1
            && DisplayCatalog.identity(id) == target.uuid && ProfileSelection.read(id) == .factory
    }

    func active() throws -> NSScreen {
        try XDRConditions.checkPower()
        let id = target.id
        guard NSApp?.isActive == true, LidReading.read(angle: hinge?.degrees()).closed == false,
              let panel = AdvancedDisplayAPI.screen(id),
              let mode = CGDisplayCopyDisplayMode(id), mode.ioDisplayModeID == modeID, mode.ioFlags == flags,
              panel.frame == frame, panel.backingScaleFactor == scale,
              target.accepts(id: id, uuid: DisplayCatalog.identity(id), mode: DisplayMode(mode),
                             online: DisplayCatalog.isOnline(id), active: CGDisplayIsActive(id) == 1,
                             awake: CGDisplayIsAsleep(id) == 0, independent: CGDisplayIsInMirrorSet(id) == 0)
        else { throw XDRIssue.changed }
        return panel
    }

    func change(gain: Double) throws -> XDRChange {
        let id = target.id
        guard samePanel() else { throw XDRIssue.occupied }
        guard let baseline = ToneCurve.read(id) else { throw XDRIssue.curve }
        let curve = try XDRCurve(original: baseline, gain: gain)
        return XDRChange(curve: curve, samePanel: samePanel, read: { ToneCurve.readTable(id) }, write: { values in
            guard samePanel() else { return false }
            if values == baseline { return baseline.write(id) }
            // 高于 1 的值超出公开色表规范。仅允许这一份受限的扩展表，必须在同一次调用中验证读回。
            guard values == curve.expanded, let panel = try? active(),
                  Self.headroom(panel) >= gain else { return false }
            return CGSetDisplayTransferByTable(id, UInt32(values.red.count), values.red, values.green, values.blue) == .success
        })
    }

    static func headroom(_ panel: NSScreen) -> Double {
        let actual = Double(panel.maximumExtendedDynamicRangeColorComponentValue)
        let potential = Double(panel.maximumPotentialExtendedDynamicRangeColorComponentValue)
        guard actual.isFinite, potential.isFinite else { return 0 }
        return min(actual, potential)
    }
}

// MARK: - 计时覆盖预热。用户主动停止、退出和系统变化都沿同一条路径撤销。
@MainActor
final class XDRTrial: ObservableObject {
    private(set) static var current: XDRTrial?
    @Published private(set) var seconds = 0
    @Published private(set) var status: String?
    @Published private(set) var failed = false

    private var screen: XDRScreen?
    private var change: XDRChange?
    private var surface: EDRSurface?
    private var timer: Task<Void, Never>?
    private var events = Set<AnyCancellable>()

    @discardableResult
    static func stopIfNeeded(for id: CGDirectDisplayID? = nil) -> Bool {
        guard let current, id == nil || id == current.screen?.target.id else { return true }
        return current.finish()
    }

    func start(_ display: DisplayInfo, gain: Double) {
        guard seconds == 0 else { return }
        failed = false
        do {
            let colors = ColorController.current
            guard Self.current == nil, !DisplayTrial.shared.busy, colors?.trialID == nil,
                  (NSApp?.delegate as? DisplayDelegate)?.hasDisplayPreview != true,
                  (colors?.brightness(for: display.id) ?? 1) == 1,
                  (colors?.settings(for: display.id) ?? ToneSettings()) == ToneSettings()
            else { throw XDRIssue.occupied }
            let target = try XDRScreen(display)
            let panel = try target.active()
            let request = try target.change(gain: gain)
            let marker = try EDRSurface(screen: panel)
            guard DisplayTrial.shared.reserve(.xdr) else {
                marker.close()
                throw XDRIssue.occupied
            }
            surface = marker
            screen = target
            change = request
            Self.current = self
            status = "等待 HDR 余量，尚未修改色表。"
            seconds = XDRChange.duration
            observe()
            let start = ContinuousClock.now
            timer = Task { [weak self] in
                while !Task.isCancelled {
                    guard self?.tick(elapsed: start.duration(to: .now)) == true else { return }
                    do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                }
            }
        } catch {
            failed = true
            status = error.localizedDescription
        }
    }

    private func tick(elapsed: Duration) -> Bool {
        guard let screen else { return false }
        do {
            let panel = try screen.active()
            let wasApplied = change?.wrote == true
            try change?.sample(headroom: XDRScreen.headroom(panel), elapsed: elapsed)
            if !wasApplied && change?.wrote == true {
                status = "已核对扩展色表。请在屏幕上确认亮度变化。"
            }
            let remaining = XDRChange.duration - Int(elapsed.components.seconds)
            if remaining != seconds { seconds = remaining }
            return true
        } catch {
            _ = finish(error)
            return false
        }
    }

    private func observe() {
        let app = NotificationCenter.default
        let workspace = NSWorkspace.shared.notificationCenter
        for (center, name) in [
            (app, NSApplication.willResignActiveNotification),
            (app, NSApplication.willTerminateNotification),
            (workspace, NSWorkspace.willSleepNotification),
            (workspace, NSWorkspace.screensDidSleepNotification),
            (workspace, NSWorkspace.sessionDidResignActiveNotification)
        ] {
            center.publisher(for: name).sink { [weak self] _ in
                MainActor.assumeIsolated { self?.stop() }
            }.store(in: &events)
        }
    }

    func stop() { _ = finish() }

    private func finish(_ reason: Error? = nil) -> Bool {
        guard Self.current === self else { return true }
        timer?.cancel()
        timer = nil
        events.removeAll()
        let applied = change?.wrote == true
        defer {
            surface?.close()
            surface = nil
            screen = nil
            change = nil
            DisplayTrial.shared.release(.xdr)
            Self.current = nil
            seconds = 0
        }
        do {
            try change?.restore()
            let outcome = applied ? "已复核原色表。" : "未写入扩展色表。"
            failed = reason != nil && (reason as? XDRIssue) != .expired
            status = (reason?.localizedDescription ?? "试用已停止。") + outcome
            return true
        } catch {
            failed = true
            status = error.localizedDescription
            return false
        }
    }
}
