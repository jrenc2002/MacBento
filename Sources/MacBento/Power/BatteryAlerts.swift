/**
 * [INPUT]: 电池页提供可见性和提醒选项。BatteryAlertIO 提供电源快照和通知权限。应用委托只恢复已开启的选项。
 * [OUTPUT]: BatteryAlerts 让页面与提醒共用一个事件源。分开记录两种方向的阈值与越线状态，启用前确认授权。
 * [POS]: Power 的按需会话。只保存开关和阈值。重启先取基线，重复事件与单点波动不重发。退出不改偏好。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Combine
import Foundation

enum BatteryAlert: String, CaseIterable {
    case low, high

    var limits: ClosedRange<Int> { self == .low ? 1...50 : 51...100 }
    var initial: Int { self == .low ? 20 : 80 }
    var enabledKey: String { "power.alert.\(rawValue).enabled" }
    var thresholdKey: String { "power.alert.\(rawValue).threshold" }

    // 正数表示还没达到阈值。电源切换和缺测期间不根据容量猜测供电方向。
    func distance(_ percent: Int, from limit: Int) -> Int {
        self == .low ? percent - limit : limit - percent
    }

    func matches(_ status: BatterySnapshot.Status) -> Bool? {
        switch status {
        case .battery: self == .low
        case .charging, .charged, .connected, .idle: self == .high
        case .absent, .unknown, .unavailable: nil
        }
    }
}

@MainActor
final class BatteryAlerts: ObservableObject {
    private(set) static var current: BatteryAlerts?

    static var shared: BatteryAlerts {
        if let current { return current }
        let session = BatteryAlerts(defaults: .standard, io: .system)
        current = session
        return session
    }

    static func resumeIfNeeded() {
        if needsLaunch(in: .standard) { _ = shared }
    }

    static func needsLaunch(in defaults: UserDefaults) -> Bool {
        BatteryAlert.allCases.contains { defaults.bool(forKey: $0.enabledKey) }
    }

    @Published private(set) var reading = BatterySnapshot(sources: nil)
    @Published private(set) var enabled = Set<BatteryAlert>()
    @Published private var thresholds = [BatteryAlert: Int]()
    @Published private(set) var requesting = false
    @Published private(set) var error: String?
    @Published private(set) var listening = false

    private let defaults: UserDefaults
    private let io: BatteryAlertIO
    private var armed = [BatteryAlert: Bool]()
    private var observation: AnyCancellable?
    private var visible = false
    private var stopped = false
    private(set) var delivery: Task<Void, Never>?

    init(defaults: UserDefaults, io: BatteryAlertIO) {
        self.defaults = defaults
        self.io = io
        for kind in BatteryAlert.allCases {
            if defaults.bool(forKey: kind.enabledKey) { enabled.insert(kind) }
            let value = defaults.integer(forKey: kind.thresholdKey)
            if kind.limits.contains(value) { thresholds[kind] = value }
        }
        updateSource()
    }

    func setVisible(_ value: Bool) {
        visible = value
        updateSource()
    }

    func threshold(_ kind: BatteryAlert) -> Int { thresholds[kind] ?? kind.initial }

    func setThreshold(_ value: Int, for kind: BatteryAlert) {
        guard kind.limits.contains(value), value != threshold(kind), !stopped else { return }
        thresholds[kind] = value
        defaults.set(value, forKey: kind.thresholdKey)
        armed[kind] = nil
        if enabled.contains(kind) { refresh() }
    }

    // MARK: - 只有电池页上的主动开启动作才可弹出通知授权。
    func setEnabled(_ value: Bool, for kind: BatteryAlert) async {
        guard !stopped, !requesting, enabled.contains(kind) != value else { return }
        error = nil
        if value {
            requesting = true
            defer { requesting = false }
            do {
                let allowed = try await io.authorized(true)
                guard !stopped, !Task.isCancelled else { return }
                guard allowed else { deny(); return }
            } catch {
                self.error = "无法申请通知权限。请用打包的 MacBento 应用重试。"
                return
            }
            enabled.insert(kind)
            defaults.set(true, forKey: kind.enabledKey)
        } else {
            enabled.remove(kind)
            defaults.removeObject(forKey: kind.enabledKey)
        }
        armed[kind] = nil
        updateSource()
    }

    func shutdown() {
        stopped = true
        updateSource()
    }

    private func deny() {
        for kind in enabled { defaults.removeObject(forKey: kind.enabledKey) }
        enabled.removeAll()
        armed.removeAll()
        error = "请在“系统设置 → 通知”允许 MacBento 发送通知，再开启提醒。"
        updateSource()
    }

    // MARK: - 页面与后台提醒共用同一个 IOPS 订阅。最后一个使用者离开时释放。
    private func updateSource() {
        if stopped || enabled.isEmpty {
            delivery?.cancel()
            delivery = nil
        }
        guard !stopped, visible || !enabled.isEmpty else {
            observation = nil
            listening = false
            reading = BatterySnapshot(sources: nil)
            return
        }
        refresh()
    }

    func refresh() {
        guard !stopped, visible || !enabled.isEmpty else { return }
        if observation == nil {
            observation = io.observe { [weak self] in self?.refresh() }
            listening = observation != nil
        }
        let next = io.read()
        if reading != next { reading = next }
        guard let percent = next.percent else { return }
        for kind in enabled {
            guard let matches = kind.matches(next.status) else { continue }
            let limit = threshold(kind)
            let distance = kind.distance(percent, from: limit)
            if distance > 0 {
                // 换向后可再次越线。同向波动至少离开两点才重新计数。
                if armed[kind] == nil || !matches || distance >= 2 { armed[kind] = true }
                continue
            }
            let crossed = armed[kind] == true
            armed[kind] = false
            if matches && crossed { deliver(kind, limit: limit) }
        }
    }

    // 授权检查期间电量、供电方向和开关都能变化。投递前按最新读数复核。
    private func deliver(_ kind: BatteryAlert, limit: Int) {
        delivery?.cancel()
        delivery = Task { [weak self] in
            guard let self else { return }
            do {
                let allowed = try await io.authorized(false)
                guard !Task.isCancelled, enabled.contains(kind), threshold(kind) == limit else { return }
                guard allowed else { deny(); return }
                guard let percent = reading.percent, kind.matches(reading.status) == true,
                      kind.distance(percent, from: limit) <= 0 else { return }
                try await io.post(kind, percent)
                if !Task.isCancelled { error = nil }
            } catch {
                if !Task.isCancelled { self.error = "未能发送电量提醒。请检查系统通知设置。" }
            }
        }
    }
}
