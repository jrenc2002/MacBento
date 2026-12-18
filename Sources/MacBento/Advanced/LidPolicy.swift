/**
 * [INPUT]: 连续铰链角度、在线清单、内屏睡眠实况、外屏状态、失联内建屏候选、角度页可见性与睡眠偏好。
 * [OUTPUT]: LidPolicy 决定内屏连接、睡眠和恢复。支持接管持久化断屏、重检时放行未确认的恢复/唤醒及单屏开盖黑屏兜底点亮。
 * [POS]: 独立于 AppKit 和硬件。角度失效不触发合盖，外接屏离线时保留内建屏连接，有独立外屏时不越权恢复未托管屏幕。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
struct LidPolicy {
    enum External { case none, independent, unavailable }
    enum Action: Equatable {
        case disconnect(DisplayEndpoint), restore(DisplayEndpoint), sleep, wake

        var isRecovery: Bool {
            switch self {
            case .restore, .wake: return true
            case .disconnect, .sleep: return false
            }
        }
    }

    private(set) var owned: DisplayEndpoint?
    private(set) var sleeping = false
    private var lastClosed: Bool?
    private var confirmed = false
    private var attempted: Action?

    // MARK: - 连续两个样本确认开合。失去信号时不能把电源标志当作角度。
    mutating func sample(_ degrees: Int?) -> Bool? {
        let closed = degrees.map { $0 == 0 }
        confirmed = closed != nil && closed == lastClosed
        lastClosed = closed
        return confirmed ? closed : nil
    }

    // 桌面变化或唤醒重检后丢弃旧角度，并清除未确认的恢复/唤醒尝试；断开/睡眠防重发仍由 retry 负责。
    mutating func resetSamples() {
        _ = sample(nil)
        clearRecoveryAttempt()
    }

    mutating func adoptDisconnected(_ panel: DisplayEndpoint?) {
        owned = panel
        clearRecoveryAttempt()
    }

    mutating func clearRecoveryAttempt() {
        if attempted?.isRecovery == true { attempted = nil }
    }

    func canPause(active: DisplayEndpoint?, online: [UInt32], external: External,
                  sleepWhenAlone: Bool, showingAngle: Bool) -> Bool {
        guard confirmed, !sleepWhenAlone, !showingAngle, owned == nil, !sleeping,
              attempted == nil, external == .none, let active else { return false }
        // 外屏分类跳过虚拟屏。暂停采样还要核实原始清单中只有这块内屏。
        return online.count == 1 && online.first == active.id
    }

    mutating func next(closed: Bool, active: DisplayEndpoint?, external: External,
                       sleepWhenAlone: Bool = false, panelAsleep: Bool? = nil,
                       missingBuiltIn: DisplayEndpoint? = nil) -> Action? {
        if active?.uuid == owned?.uuid { owned = nil }
        // 外部唤醒使上一次睡眠失效。系统自行睡眠时不接管唤醒。
        if panelAsleep == false { sleeping = false }
        let action: Action?
        if let owned, !closed || external == .none {
            action = .restore(owned)
        } else if sleeping, !closed || external == .independent || !sleepWhenAlone {
            action = .wake
        } else if !closed, active == nil, external == .none, let missingBuiltIn {
            action = .restore(missingBuiltIn)
        } else if closed, let active {
            switch external {
            case .independent: action = .disconnect(active)
            case .none: action = sleepWhenAlone && !sleeping && panelAsleep != true ? .sleep : nil
            case .unavailable: action = nil
            }
        } else {
            action = nil
        }
        // 同一状态下不反复发送被拒绝的请求。手动重新检测可重试。
        guard attempted != action else { return nil }
        attempted = action
        return action
    }

    mutating func confirm(_ action: Action) {
        switch action {
        case .disconnect(let panel): owned = panel
        case .restore: owned = nil
        case .sleep: sleeping = true
        case .wake: sleeping = false
        }
        attempted = nil
    }

    mutating func retry() { attempted = nil }
}
