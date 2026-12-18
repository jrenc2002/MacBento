/**
 * [INPUT]: 依赖 AdvancedDisplayAPI 的实时读写与持久化断屏记录、AppKit 的屏幕变化和唤醒通知以及独立确认窗。
 * [OUTPUT]: 提供试用、恢复、重连和显示器睡眠。画面保护、虚拟屏连接、自动化、XDR、传输色彩与手动试用互斥，确认后更新已选项目。手动控制与合盖共用同一条睡眠请求。
 * [POS]: Advanced 的事务协调者。持久化本应用手动断开的设备并在重启、唤醒或忙碌结束后补检兜底。外部已断开的内建屏只响应手动重连。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import Combine

struct DisplayPreview {
    let target: DisplayEndpoint
    let original: AdvancedSetting
    let requested: AdvancedSetting
    let start: ContinuousClock.Instant
    static let timeout = 15

    enum Decision: Equatable {
        case wait, allowConfirmation, restore
    }

    func decision(now: ContinuousClock.Instant, observed: AdvancedSetting?, hasOtherScreen: Bool) -> Decision {
        if start.duration(to: now) >= .seconds(Self.timeout) { return .restore }
        if requested == .connected(false), !hasOtherScreen { return .restore }
        if requested == observed { return .allowConfirmation }
        return start.duration(to: now) < .seconds(5) ? .wait : .restore
    }
}

@MainActor
final class DisplayTrial: ObservableObject {
    typealias API = AdvancedDisplayAPI
    static let shared = DisplayTrial()
    @Published private(set) var busy = false
    @Published private(set) var seconds = DisplayPreview.timeout
    @Published private(set) var canConfirm = false
    @Published private(set) var disconnected: [DisplayEndpoint] = []
    @Published var issue: String?

    private var recovery: ModePreferences?
    var recoveringName: String? { recovery == nil ? nil : trial?.requested.protectedName }
    private let recoveryStore = DisplayRecoveryStore(defaults: .standard)
    private var trial: DisplayPreview?
    private var panel: NSPanel?
    private var timer: Task<Void, Never>?
    private var observers = Set<AnyCancellable>()

    private init() {
        let saved = recoveryStore.loadManualDisconnected()
        disconnected = saved.filter { API.onlineID($0) == nil }
        if disconnected.count != saved.count { recoveryStore.saveManualDisconnected(disconnected) }
        let center = NotificationCenter.default
        center.publisher(for: NSApplication.willTerminateNotification)
            .sink { [weak self] _ in self?.restoreBeforeExit() }.store(in: &observers)
        center.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.checkRemainingDisplays() }.store(in: &observers)
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        workspaceCenter.publisher(for: NSWorkspace.didWakeNotification)
            .merge(with: workspaceCenter.publisher(for: NSWorkspace.screensDidWakeNotification))
            .debounce(for: .milliseconds(500), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.checkRemainingDisplays() }.store(in: &observers)
        if !disconnected.isEmpty {
            Task { @MainActor [weak self] in self?.checkRemainingDisplays() }
        }
    }

    // 虚拟屏、XDR 与传输色彩沿用模式保护、布局和模拟合盖的忙碌状态。只允许占用方释放。
    enum Reservation { case xdr, signal, virtual }
    private var reservation: Reservation?

    func reserve(_ purpose: Reservation) -> Bool {
        guard !busy, reservation == nil else { return false }
        reservation = purpose
        busy = true
        return true
    }

    func release(_ purpose: Reservation) {
        guard reservation == purpose else { return }
        reservation = nil
        busy = false
        if !disconnected.isEmpty { checkRemainingDisplays() }
    }

    func automate(_ change: DisplayAdjustment, on screen: DisplayInfo) async throws -> AdvancedSetting {
        guard !busy, ColorController.current?.trialID == nil,
              (NSApp?.delegate as? DisplayDelegate)?.hasDisplayPreview != true else { throw DisplayAdjustment.Issue.busy }
        guard ModeRecovery.canApply(screen, among: DisplayCatalog.screens(includeModes: false)) else {
            throw DisplayAdjustment.Issue.changed
        }
        busy = true
        defer { busy = false }
        let confirmed = try await AdjustmentIO.system(screen).apply(change, state: API.snapshot(screen.id))
        ModePreferences(defaults: .standard).acceptAppearance(confirmed, for: screen.uuid)
        return confirmed
    }

    func begin(_ value: AdvancedSetting, for id: CGDirectDisplayID,
               recovery: ModePreferences? = nil, expected: String? = nil) {
        guard !busy else { return }
        guard let target = API.endpoint(id), expected == nil || target.uuid == expected,
              let old = API.current(value, on: target) else {
            issue = "无法读取原设置，已取消切换。"
            return
        }
        guard old != value else { return }
        if let recovery {
            guard expected == target.uuid, recovery[target.uuid].nextAppearance(in: API.snapshot(id)) == value,
                  recovery.suspend(value, for: target.uuid) else { return }
        }
        issue = nil
        busy = true
        seconds = DisplayPreview.timeout
        canConfirm = false
        do {
            if recovery != nil { try API.applyExact(value, to: target) }
            else { try API.apply(value, to: target) }
            self.recovery = recovery
            trial = DisplayPreview(target: target, original: old, requested: value, start: .now)
            timer = Task { [weak self] in
                while !Task.isCancelled {
                    self?.inspect()
                    try? await Task.sleep(for: .milliseconds(300))
                }
            }
        } catch {
            issue = error.localizedDescription
            busy = false
        }
    }

    // MARK: - 计时与确认共享一次状态判定
    private func inspect() {
        guard let trial else { return }
        // 切换时桌面会短暂消失。缺少原桌面时只等待，不确认，也不改写重连后的其他编号。
        let verified = recovery == nil || matches(trial)
        let now = ContinuousClock.now
        seconds = max(0, DisplayPreview.timeout - Int(trial.start.duration(to: now).components.seconds))
        switch trial.decision(now: now, observed: verified ? API.current(trial.requested, on: trial.target) : nil,
                              hasOtherScreen: trial.requested != .connected(false) ||
                                  API.hasVisibleDisplay(except: trial.target.id)) {
        case .restore:
            if seconds > 0 { issue = "系统没有确认新设置，正在恢复原设置。" }
            revert()
        case .wait:
            canConfirm = false
        case .allowConfirmation:
            canConfirm = true
            if panel == nil {
                panel = AdvancedConfirmation.makePanel(trial: self, display: trial.target.name)
                panel?.makeKeyAndOrderFront(nil)
            }
        }
    }

    private func matches(_ preview: DisplayPreview) -> Bool {
        let screens = DisplayCatalog.screens(includeModes: false)
        guard let current = screens.first(where: { $0.id == preview.target.id && $0.uuid == preview.target.uuid })
        else { return false }
        return ModeRecovery.canApply(current, among: screens)
    }

    func confirm() {
        inspect()
        guard let trial, canConfirm else { return }
        if trial.requested == .connected(false) { remember(trial.target) }
        let store = recovery ?? ModePreferences(defaults: .standard)
        store.acceptAppearance(trial.requested, for: trial.target.uuid, recovering: recovery != nil)
        stopPreview()
        busy = false
        if !disconnected.isEmpty { checkRemainingDisplays() }
    }

    func revert() {
        guard let trial else { return }
        let automatic = recovery != nil
        stopPreview()
        if automatic {
            do {
                try restoreAppearance(trial)
                verify(trial.original, on: trial.target)
            } catch {
                issue = "无法确认原屏或画面已改变，已停止还原。"
                busy = false
            }
            return
        }
        if trial.original == .connected(true) { remember(trial.target) }
        restore(trial.original, on: trial.target)
    }

    private func restoreAppearance(_ preview: DisplayPreview) throws {
        guard matches(preview), let reading = API.current(preview.original, on: preview.target),
              reading == preview.requested || reading == preview.original else { throw DisplayAdjustment.Issue.changed }
        try API.applyExact(preview.original, to: preview.target)
    }

    private func stopPreview() {
        recovery = nil
        timer?.cancel()
        timer = nil
        trial = nil
        panel?.orderOut(nil)
        panel = nil
        canConfirm = false
    }

    // MARK: - 恢复也要读回，失败时保留重试入口
    private func remember(_ target: DisplayEndpoint) {
        if !disconnected.contains(where: { $0.uuid == target.uuid }) {
            disconnected.append(target)
            recoveryStore.saveManualDisconnected(disconnected)
        }
    }

    func reconnect(_ target: DisplayEndpoint) {
        guard !busy else { return }
        issue = nil
        busy = true
        if disconnected.contains(where: { $0.uuid == target.uuid }) {
            restore(.connected(true), on: target)
        } else {
            do {
                try API.reconnectBuiltIn(target)
                verify(.connected(true), on: target)
            } catch {
                issue = error.localizedDescription
                busy = false
            }
        }
    }

    private func restore(_ value: AdvancedSetting, on target: DisplayEndpoint) {
        do {
            try API.apply(value, to: target)
        } catch {
            issue = "恢复失败。\(error.localizedDescription)"
            busy = false
            return
        }
        verify(value, on: target)
    }

    private func verify(_ value: AdvancedSetting, on target: DisplayEndpoint) {
        Task {
            var succeeded = false
            defer {
                busy = false
                if !disconnected.isEmpty, succeeded || value != .connected(true) {
                    checkRemainingDisplays()
                }
            }
            for _ in 0..<20 {
                try? await Task.sleep(for: .milliseconds(250))
                if API.current(value, on: target) == value {
                    succeeded = true
                    if value == .connected(true) {
                        disconnected.removeAll { $0.uuid == target.uuid }
                        recoveryStore.saveManualDisconnected(disconnected)
                    }
                    return
                }
            }
            issue = "未能确认「\(target.name)」恢复。请在系统设置中检查显示器。"
        }
    }

    private func checkRemainingDisplays() {
        guard !busy else { return }
        let before = disconnected.count
        disconnected.removeAll { API.onlineID($0) != nil }
        if disconnected.count != before { recoveryStore.saveManualDisconnected(disconnected) }
        if let target = disconnected.first, !API.hasVisibleDisplay(except: target.id) {
            reconnect(target)
        }
    }

    private func restoreBeforeExit() {
        if let trial {
            if recovery != nil { try? restoreAppearance(trial) }
            else { try? API.apply(trial.original, to: trial.target) }
        }
        var remaining = [DisplayEndpoint]()
        for target in disconnected {
            try? API.apply(.connected(true), to: target)
            if API.onlineID(target) == nil { remaining.append(target) }
        }
        disconnected = remaining
        recoveryStore.saveManualDisconnected(remaining)
    }

    func sleepAll() {
        guard !busy else { return }
        issue = nil
        Self.requestDisplaySleep { [weak self] error in self?.issue = error }
    }

    static func requestDisplaySleep(completion: @escaping @MainActor (String?) -> Void) {
        let command = Process()
        command.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        command.arguments = ["displaysleepnow"]
        command.terminationHandler = { result in
            let failure = result.terminationStatus != 0
            Task { @MainActor in completion(failure ? "系统拒绝让显示器睡眠。" : nil) }
        }
        do { try command.run() } catch { completion(error.localizedDescription) }
    }
}
