/**
 * [INPUT]: LidSensor 提供角度。应用委托或工作区报告桌面变化与唤醒。DisplayRecoveryStore 持久化断屏与内建屏身份。
 * [OUTPUT]: LidModeController 按 LidPolicy 启停单个采样任务，核验内屏连接与唤醒结果，并在启动、唤醒、失败重试和退出时兜底恢复内建屏。
 * [POS]: 仅内屏且无监测需求时释放传感器。启用或存在待恢复状态时订阅唤醒和会话激活通知，由 DisplayTrial 请求关屏。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import Combine
import IOKit.pwr_mgt

// MARK: - 串行读取，不让传感器延迟阻塞菜单交互。
private actor HingeMonitor {
    private var sensor: LidSensor?

    func sample() -> Int? {
        if sensor == nil { sensor = LidSensor() }
        let value = sensor?.degrees()
        if value == nil { sensor = nil }
        return value
    }
}

@MainActor
final class LidModeController: ObservableObject {
    private typealias API = AdvancedDisplayAPI
    static let preference = "simulateClosedLid"
    static let sleepPreference = "sleepDisplayOnLidClose"
    private let defaults: UserDefaults
    private let recoveryStore: DisplayRecoveryStore
    @Published private(set) var enabled = false
    @Published var sleepWhenAlone: Bool {
        didSet {
            guard oldValue != sleepWhenAlone else { return }
            defaults.set(sleepWhenAlone, forKey: Self.sleepPreference)
            observeWake()
            message = nil
            policy.retry()
            recheck()
            if !sleepWhenAlone && policy.sleeping && !applying { perform(.wake) }
        }
    }
    @Published private(set) var reading: LidReading?
    @Published private(set) var message: String?
    private var policy = LidPolicy()
    private var monitor: Task<Void, Never>?
    private var wakeObservers = Set<AnyCancellable>()
    private var retryTask: Task<Void, Never>?
    private var recoveryRetries = 0
    private var showingAngle = false
    private var revision: UInt = 0
    private var applying = false
    private var needsUpdate = true
    private var previous: Bool?
    private var activity: IOPMAssertionID = 0
    var isPreviewing: () -> Bool = { false }
    var onChange: (() -> Void)?
    var pendingRestoreDisplay: DisplayEndpoint? { policy.owned }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        recoveryStore = DisplayRecoveryStore(defaults: defaults)
        sleepWhenAlone = defaults.bool(forKey: Self.sleepPreference)
        if let saved = recoveryStore.loadLidDisconnected() {
            if API.onlineID(saved) != nil {
                recoveryStore.saveLidDisconnected(nil)
            } else {
                policy.adoptDisconnected(saved)
            }
        }
        observeWake()
    }

    static func needsLaunch(in defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: preference)
    }

    func start() {
        guard !enabled, Self.needsLaunch(in: defaults) else { return }
        enabled = true
        observeWake()
        recheck()
    }

    func refresh() {
        recoveryRetries = 0
        retryTask?.cancel()
        retryTask = nil
        let sample = LidReading.read()
        reading = sample
        if enabled {
            policy.retry()
            recheck()
        }
        onChange?()
    }

    func screensChanged() {
        recoveryRetries = 0
        retryTask?.cancel()
        retryTask = nil
        if enabled { recheck() }
        else if policy.owned != nil || policy.sleeping { restoreIfNeeded() }
    }

    func recoverOrphanedIfNeeded() {
        guard !applying else { return }
        if let saved = policy.owned ?? recoveryStore.loadLidDisconnected() {
            if API.onlineID(saved) != nil {
                recoveryStore.saveLidDisconnected(nil)
                if policy.owned == saved { policy.confirm(.restore(saved)) }
                observeWake()
            } else {
                if policy.owned == nil {
                    policy.adoptDisconnected(saved)
                    observeWake()
                }
                if !enabled || Self.displays().external == .none || LidReading.read().closed == false {
                    perform(.restore(saved))
                }
            }
            return
        }
        if Self.currentPanel() == nil, Self.displays().external == .none,
           let missing = API.missingBuiltIn(among: DisplayCatalog.screens(includeModes: false), defaults: defaults),
           missing.lid.closed == false {
            perform(.restore(missing.target))
        }
    }

    func restoreBeforeExit() {
        retryTask?.cancel()
        retryTask = nil
        recoveryRetries = 0
        stopMonitoring()
        wakeObservers.removeAll()
        if let target = policy.owned ?? recoveryStore.loadLidDisconnected() {
            try? API.apply(.connected(true), to: target)
            if API.onlineID(target) != nil {
                recoveryStore.saveLidDisconnected(nil)
                policy.confirm(.restore(target))
            }
        }
        if policy.sleeping {
            _ = IOPMAssertionDeclareUserActivity("MacBento Exit" as CFString, kIOPMUserActiveLocal, &activity)
        }
    }

    func setShowingAngle(_ visible: Bool) {
        guard showingAngle != visible else { return }
        showingAngle = visible
        if enabled { recheck() }
        else if visible { refresh() }
    }

    func setEnabled(_ enabled: Bool) {
        guard self.enabled != enabled else { return }
        if enabled {
            refresh()
            guard reading?.angle != nil else {
                message = "无法读取铰链角度，未启用模拟合盖。"
                return
            }
        }
        self.enabled = enabled
        defaults.set(enabled, forKey: Self.preference)
        message = nil
        observeWake()
        if enabled { recheck() }
        else {
            recoveryRetries = 0
            retryTask?.cancel()
            retryTask = nil
            stopMonitoring()
            policy.retry()
            restoreIfNeeded()
        }
    }

    private func observeWake() {
        wakeObservers.removeAll()
        guard enabled || policy.owned != nil || policy.sleeping else { return }
        let center = NSWorkspace.shared.notificationCenter
        let notifications: [Notification.Name] = [
            NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidBecomeActiveNotification
        ]
        for name in notifications {
            center.publisher(for: name)
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in self?.handleWake() }
                .store(in: &wakeObservers)
        }
    }

    private func handleWake() {
        recoveryRetries = 0
        retryTask?.cancel()
        retryTask = nil
        policy.clearRecoveryAttempt()
        if enabled { recheck() }
        else { restoreIfNeeded() }
    }

    // MARK: - 复用已有任务。外屏插拔、唤醒或切换睡眠偏好后，丢弃正在读取的旧样本。
    private func recheck() {
        guard enabled else { return }
        revision &+= 1
        policy.resetSamples()
        needsUpdate = true
        guard monitor == nil else { return }
        monitor = Task { [weak self] in
            let hinge = HingeMonitor()
            while !Task.isCancelled {
                guard let revision = self?.revision else { return }
                let angle = await hinge.sample()
                guard !Task.isCancelled, self != nil else { return }
                guard self?.revision == revision else { continue }
                self?.receive(angle)
                guard !Task.isCancelled else { return }
                do {
                    let delay: Duration
                    if angle == nil {
                        let pendingRecovery = self?.policy.owned != nil || self?.policy.sleeping == true
                        delay = pendingRecovery ? .milliseconds(1500) : .seconds(4)
                    } else {
                        delay = .milliseconds(650)
                    }
                    try await Task.sleep(for: delay, tolerance: .milliseconds(100))
                } catch { return }
            }
        }
    }

    private func stopMonitoring() {
        monitor?.cancel()
        monitor = nil
        previous = nil
        policy.resetSamples()
    }

    private func receive(_ angle: Int?) {
        if reading == nil || angle != reading?.angle {
            let prior = reading?.closed
            reading = LidReading.read(angle: angle)
            if prior != reading?.closed { onChange?() }
        }
        let stable = policy.sample(angle)
        guard !applying, !isPreviewing() else { return }
        if angle == nil {
            message = "暂时读不到铰链角度，已暂停自动关屏。"
            needsUpdate = true
            if policy.owned != nil, Self.displays().external == .none || reading?.closed == false {
                restoreIfNeeded()
            }
            return
        }
        guard let closed = stable, previous != closed || needsUpdate else { return }
        needsUpdate = false
        previous = closed
        let (external, online) = Self.displays()
        let active = Self.currentPanel()
        if let active {
            recoveryStore.recordBuiltIn(active)
            if policy.owned?.uuid == active.uuid {
                recoveryStore.saveLidDisconnected(nil)
                policy.confirm(.restore(active))
                observeWake()
            }
        }
        let asleep = active.flatMap { panel -> Bool? in
            switch CGDisplayIsAsleep(panel.id) {
            case 0: return false
            case 1: return true
            default: return nil
            }
        }
        let missingBuiltIn = active == nil
            ? API.missingBuiltIn(among: DisplayCatalog.screens(includeModes: false), defaults: defaults)?.target
            : nil
        if let action = policy.next(closed: closed, active: active, external: external,
                                    sleepWhenAlone: sleepWhenAlone, panelAsleep: asleep,
                                    missingBuiltIn: missingBuiltIn) {
            perform(action)
        } else if policy.canPause(active: active, online: online, external: external,
                                  sleepWhenAlone: sleepWhenAlone, showingAngle: showingAngle) {
            stopMonitoring()
            reading = nil
            message = nil
        } else if closed && active == nil && external == .independent {
            message = "内建屏已关闭，外接屏保持使用。"
        } else if closed && external == .unavailable {
            message = "外接屏尚未独立显示，保持当前连接。"
        } else if !closed && policy.owned == nil {
            message = nil
        }
    }

    // MARK: - 重新枚举在线设备。休眠、镜像或身份不明的外屏不能作为断开依据。
    private static func currentPanel() -> DisplayEndpoint? {
        for screen in NSScreen.screens {
            guard let id = screen.deviceDescription[.init("NSScreenNumber")] as? UInt32,
                  CGDisplayIsBuiltin(id) == 1 else { continue }
            return API.endpoint(id)
        }
        return nil
    }

    private static func displays() -> (external: LidPolicy.External, online: [CGDirectDisplayID]) {
        var count: UInt32 = 0
        var ids = [CGDirectDisplayID](repeating: 0, count: 128)
        // 内屏已由本功能断开时，拔掉外屏会短暂留下空清单。此时仍须恢复内屏。
        guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success, count <= ids.count else {
            return (.unavailable, [])
        }
        ids.removeLast(ids.count - Int(count))
        var result = LidPolicy.External.none
        for id in ids where CGDisplayIsBuiltin(id) == 0 {
            let virtual = API.isVirtual(id)
            if virtual == true { continue }
            result = .unavailable
            if virtual == false, CGDisplayIsAsleep(id) == 0, CGDisplayIsActive(id) == 1,
               CGDisplayIsInMirrorSet(id) == 0 { return (.independent, ids) }
        }
        return (result, ids)
    }

    private func restoreIfNeeded() {
        guard !applying else { return }
        if let target = policy.owned { perform(.restore(target)) }
        else if policy.sleeping { perform(.wake) }
    }

    private func perform(_ action: LidPolicy.Action) {
        message = nil
        applying = true
        switch action {
        case .disconnect(let target), .restore(let target):
            let restoring = action == .restore(target)
            do {
                if !restoring {
                    guard Self.currentPanel() == target, Self.displays().external == .independent,
                          CGDisplayIsBuiltin(target.id) == 1 else {
                        throw AdvancedDisplayError("屏幕已变化，已取消断开内建屏。")
                    }
                    recoveryStore.saveLidDisconnected(target)
                }
                try API.apply(.connected(restoring), to: target)
                verify(action, failure: "系统未确认内建屏连接变化，请重新检测。") {
                    (API.onlineID(target) != nil) == restoring
                }
            } catch { finish(action, error: error.localizedDescription) }
        case .sleep:
            guard enabled, sleepWhenAlone, Self.displays().external == .none, let active = Self.currentPanel(),
                  CGDisplayIsAsleep(active.id) == 0 else { applying = false; return }
            DisplayTrial.requestDisplaySleep { [weak self] error in
                if let error { self?.finish(action, error: error); return }
                self?.verify(action, failure: "系统未确认内建屏睡眠，请重新检测。") {
                    guard let id = API.onlineID(active) else { return false }
                    return CGDisplayIsAsleep(id) == 1
                }
            }
        case .wake:
            let result = IOPMAssertionDeclareUserActivity("MacBento Lid Open" as CFString,
                                                         kIOPMUserActiveLocal, &activity)
            guard result == kIOReturnSuccess else {
                finish(action, error: "系统未接受唤醒请求。")
                return
            }
            if let active = Self.currentPanel() {
                verify(action, attempts: 10, failure: "系统未确认内建屏唤醒，请重新检测。") {
                    guard let id = API.onlineID(active) else { return false }
                    return CGDisplayIsAsleep(id) == 0
                }
            } else {
                finish(action)
            }
        }
    }

    private func verify(_ action: LidPolicy.Action, attempts: Int = 20, failure: String,
                        confirmed: @escaping @MainActor () -> Bool) {
        Task { [weak self] in
            for _ in 0..<attempts {
                try? await Task.sleep(for: .milliseconds(200))
                guard self != nil else { return }
                if confirmed() { self?.finish(action); return }
            }
            self?.finish(action, error: failure)
        }
    }

    private func finish(_ action: LidPolicy.Action, error: String? = nil) {
        applying = false
        if let error {
            message = error
            if case .disconnect(let target) = action, API.onlineID(target) != nil {
                recoveryStore.saveLidDisconnected(nil)
            }
            if action.isRecovery, recoveryRetries < 6 {
                recoveryRetries += 1
                retryTask?.cancel()
                retryTask = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(1500))
                    guard !Task.isCancelled, let self else { return }
                    self.policy.clearRecoveryAttempt()
                    if self.enabled { self.recheck() }
                    else {
                        self.restoreIfNeeded()
                        if !self.applying { self.recoverOrphanedIfNeeded() }
                    }
                }
            }
            observeWake()
            return
        }
        recoveryRetries = 0
        retryTask?.cancel()
        retryTask = nil
        policy.confirm(action)
        if case .restore = action { recoveryStore.saveLidDisconnected(nil) }
        observeWake()
        needsUpdate = true
        onChange?()
        if !enabled { restoreIfNeeded() }
        else if action == .sleep && !sleepWhenAlone { perform(.wake) }
    }
}
