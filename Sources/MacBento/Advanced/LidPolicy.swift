/**
 * [INPUT]: 连续铰链角度、内屏睡眠实况、外屏状态与用户独立选择的无外屏睡眠偏好。
 * [OUTPUT]: LidPolicy 在外屏可用时切换内屏连接。无外屏时仅按明确选择请求睡眠，只恢复自己的操作。
 * [POS]: 独立于 AppKit 和硬件。角度失效不触发合盖，外接屏离线时保留内建屏连接。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
struct LidPolicy {
    enum External { case none, independent, unavailable }
    enum Action: Equatable {
        case disconnect(DisplayEndpoint), restore(DisplayEndpoint), sleep, wake
    }

    private(set) var owned: DisplayEndpoint?
    private(set) var sleeping = false
    private var lastClosed: Bool?
    private var attempted: Action?

    // MARK: - 连续两个样本确认开合。失去信号时不能把电源标志当作角度。
    mutating func sample(_ degrees: Int?) -> Bool? {
        let closed = degrees.map { $0 == 0 }
        defer { lastClosed = closed }
        return closed == lastClosed ? closed : nil
    }

    mutating func next(closed: Bool, active: DisplayEndpoint?, external: External,
                       sleepWhenAlone: Bool = false, panelAsleep: Bool? = nil) -> Action? {
        if active?.uuid == owned?.uuid { owned = nil }
        // 外部唤醒使上一次睡眠失效。系统自行睡眠时不接管唤醒。
        if panelAsleep == false { sleeping = false }
        let action: Action?
        if let owned, !closed || external == .none {
            action = .restore(owned)
        } else if sleeping, !closed || external == .independent || !sleepWhenAlone {
            action = .wake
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
