/**
 * [INPUT]: 依赖 AdvancedDisplayAPI 的实时读写、AppKit 的屏幕变化通知和独立确认窗。
 * [OUTPUT]: 提供试用、恢复、重连和显示器睡眠。自动化切换与手动试用互斥。手动控制与合盖共用同一条睡眠请求。
 * [POS]: Advanced 的事务协调者。仅记住本应用断开的设备。外部已断开的内建屏只响应手动重连。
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

    private var trial: DisplayPreview?
    private var panel: NSPanel?
    private var timer: Task<Void, Never>?
    private var observers = Set<AnyCancellable>()

    private init() {
        let center = NotificationCenter.default
        center.publisher(for: NSApplication.willTerminateNotification)
            .sink { [weak self] _ in self?.restoreBeforeExit() }.store(in: &observers)
        center.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.checkRemainingDisplays() }.store(in: &observers)
    }

    func automate(_ change: DisplayAdjustment, on screen: DisplayInfo) async throws -> AdvancedSetting {
        guard !busy, ColorController.current?.trialID == nil,
              (NSApp?.delegate as? DisplayDelegate)?.hasDisplayPreview != true else { throw DisplayAdjustment.Issue.busy }
        guard ModeRecovery.canApply(screen, among: DisplayCatalog.screens(includeModes: false)) else {
            throw DisplayAdjustment.Issue.changed
        }
        busy = true
        defer { busy = false }
        return try await AdjustmentIO.system(screen).apply(change, state: API.snapshot(screen.id))
    }

    func begin(_ value: AdvancedSetting, for id: CGDirectDisplayID) {
        guard !busy else { return }
        guard let target = API.endpoint(id), let old = API.current(value, on: target) else {
            issue = "无法读取原设置，已取消切换。"
            return
        }
        guard old != value else { return }
        issue = nil
        busy = true
        seconds = DisplayPreview.timeout
        canConfirm = false
        do {
            try API.apply(value, to: target)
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
        let now = ContinuousClock.now
        seconds = max(0, DisplayPreview.timeout - Int(trial.start.duration(to: now).components.seconds))
        switch trial.decision(now: now, observed: API.current(trial.requested, on: trial.target),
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

    func confirm() {
        inspect()
        guard let trial, canConfirm else { return }
        if trial.requested == .connected(false) { remember(trial.target) }
        stopPreview()
        busy = false
    }

    func revert() {
        guard let trial else { return }
        stopPreview()
        if trial.original == .connected(true) { remember(trial.target) }
        restore(trial.original, on: trial.target)
    }

    private func stopPreview() {
        timer?.cancel()
        timer = nil
        trial = nil
        panel?.orderOut(nil)
        panel = nil
        canConfirm = false
    }

    // MARK: - 恢复也要读回，失败时保留重试入口
    private func remember(_ target: DisplayEndpoint) {
        if !disconnected.contains(where: { $0.uuid == target.uuid }) { disconnected.append(target) }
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
            defer { busy = false }
            for _ in 0..<20 {
                try? await Task.sleep(for: .milliseconds(250))
                if API.current(value, on: target) == value {
                    if value == .connected(true) {
                        disconnected.removeAll { $0.uuid == target.uuid }
                    }
                    return
                }
            }
            issue = "未能确认「\(target.name)」恢复。请在系统设置中检查显示器。"
        }
    }

    private func checkRemainingDisplays() {
        guard !busy else { return }
        disconnected.removeAll { API.onlineID($0) != nil }
        if let target = disconnected.first, !API.hasVisibleDisplay(except: target.id) {
            reconnect(target)
        }
    }

    private func restoreBeforeExit() {
        if let trial { try? API.apply(trial.original, to: trial.target) }
        for target in disconnected { try? API.apply(.connected(true), to: target) }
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
