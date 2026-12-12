/**
 * [INPUT]: LidSensor 提供实测角度，Workspace 通知桌面变化。LidPolicy 根据外屏状态选择动作。
 * [OUTPUT]: LidModeController 持久保存模拟合盖开关，显示角度与错误，验证每次内建屏连接变化。
 * [POS]: 仅启用时保留传感器。连接控制沿用 AdvancedDisplayAPI，显示器睡眠由 DisplayTrial 发起。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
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
    private static let preference = "simulateClosedLid"
    @Published private(set) var enabled = false
    @Published private(set) var reading: LidReading?
    @Published private(set) var message: String?
    private var policy = LidPolicy()
    private var monitor: Task<Void, Never>?
    private var applying = false
    private var needsUpdate = true
    private var previous: Bool?
    private var activity: IOPMAssertionID = 0
    var isPreviewing: () -> Bool = { false }
    var onChange: (() -> Void)?

    func start() {
        guard UserDefaults.standard.bool(forKey: Self.preference) else { return }
        enabled = true
        watch()
    }

    func refresh() {
        let sample = LidReading.read()
        reading = sample
        if enabled {
            policy.retry()
            needsUpdate = true
        }
        onChange?()
    }

    func screensChanged() { needsUpdate = true }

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
        UserDefaults.standard.set(enabled, forKey: Self.preference)
        message = nil
        if enabled { watch() }
        else {
            monitor?.cancel()
            monitor = nil
            previous = nil
            _ = policy.sample(nil)
            policy.retry()
            restoreIfNeeded()
        }
    }

    private func watch() {
        monitor?.cancel()
        needsUpdate = true
        monitor = Task { [weak self] in
            let hinge = HingeMonitor()
            while !Task.isCancelled {
                let angle = await hinge.sample()
                guard !Task.isCancelled, self != nil else { return }
                self?.receive(angle)
                do {
                    try await Task.sleep(for: angle == nil ? .seconds(4) : .milliseconds(650),
                                         tolerance: .milliseconds(100))
                } catch { return }
            }
        }
    }

    private func receive(_ angle: Int?) {
        if reading == nil || angle != reading?.angle {
            let prior = reading?.closed
            reading = LidReading.read(angle: angle)
            if prior != reading?.closed { onChange?() }
        }
        let stable = policy.sample(angle)
        guard !applying, !isPreviewing(), !DisplayTrial.shared.busy else { return }
        if angle == nil {
            message = "暂时读不到铰链角度，已暂停自动关屏。"
            needsUpdate = true
            if policy.owned != nil, Self.external() == .none { restoreIfNeeded() }
            return
        }
        guard let closed = stable, previous != closed || needsUpdate else { return }
        needsUpdate = false
        previous = closed
        let external = Self.external()
        let active = Self.currentPanel()
        if let action = policy.next(closed: closed, active: active, external: external) {
            perform(action)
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

    private static func external() -> LidPolicy.External {
        var count: UInt32 = 0
        var ids = [CGDirectDisplayID](repeating: 0, count: 128)
        // 内屏已由本功能断开时，拔掉外屏会短暂留下空清单。此时仍须恢复内屏。
        guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success else {
            return .unavailable
        }
        var result = LidPolicy.External.none
        for id in ids.prefix(Int(count)) where CGDisplayIsBuiltin(id) == 0 {
            let virtual = API.isVirtual(id)
            if virtual == true { continue }
            result = .unavailable
            if virtual == false, CGDisplayIsAsleep(id) == 0, CGDisplayIsActive(id) == 1,
               CGDisplayIsInMirrorSet(id) == 0 { return .independent }
        }
        return result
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
                    guard Self.currentPanel() == target, Self.external() == .independent,
                          CGDisplayIsBuiltin(target.id) == 1 else {
                        throw AdvancedDisplayError("屏幕已变化，已取消断开内建屏。")
                    }
                }
                try API.apply(.connected(restoring), to: target)
                Task { [weak self] in
                    for _ in 0..<20 {
                        try? await Task.sleep(for: .milliseconds(200))
                        if (API.onlineID(target) != nil) == restoring {
                            self?.finish(action)
                            return
                        }
                    }
                    self?.finish(action, error: "系统未确认内建屏连接变化，请重新检测。")
                }
            } catch { finish(action, error: error.localizedDescription) }
        case .sleep:
            guard Self.external() == .none, let active = Self.currentPanel(),
                  CGDisplayIsAsleep(active.id) == 0 else { applying = false; return }
            DisplayTrial.requestDisplaySleep { [weak self] in self?.finish(action, error: $0) }
        case .wake:
            let result = IOPMAssertionDeclareUserActivity("OpenBetterDisplay Lid Open" as CFString,
                                                         kIOPMUserActiveLocal, &activity)
            finish(action, error: result == kIOReturnSuccess ? nil : "系统未接受唤醒请求。")
        }
    }

    private func finish(_ action: LidPolicy.Action, error: String? = nil) {
        applying = false
        if let error { message = error; return }
        policy.confirm(action)
        needsUpdate = true
        onChange?()
        if !enabled { restoreIfNeeded() }
    }
}
