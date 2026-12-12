/**
 * [INPUT]: 电源页、菜单和按键提供防休眠请求。应用委托通知桌面变化。IOKit 提供可释放的请求编号。
 * [OUTPUT]: AwakeSession 合并全局、指定屏幕和限时请求。只保存用户明确开启的全局与按屏偏好。
 * [POS]: Power 的防休眠边界。独立于模拟合盖。仅阻止空闲睡眠，不模拟用户操作或修改系统偏好。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import IOKit.pwr_mgt

enum AwakeScope: String, CaseIterable {
    case mac = "仅 Mac"
    case displays = "Mac 和显示器"
}

enum AwakeLength: Int, CaseIterable {
    case quarter = 15, half = 30, hour = 60, twoHours = 120, fourHours = 240, untilQuit = 0

    var title: String {
        switch self {
        case .untilQuit: "直到退出"
        case .quarter, .half: "\(rawValue) 分钟"
        default: "\(rawValue / 60) 小时"
        }
    }
}

// MARK: - 操作系统在进程退出时回收请求。正常结束时主动释放编号。
struct IdlePower {
    var acquire: (AwakeScope) -> IOPMAssertionID?
    var release: (IOPMAssertionID) -> Bool

    static let system = IdlePower(acquire: { scope in
        let type = scope == .mac ? kIOPMAssertionTypePreventUserIdleSystemSleep
                                : kIOPMAssertionTypePreventUserIdleDisplaySleep
        var token = IOPMAssertionID(0)
        let result = IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                  "MacBento · \(scope.rawValue)防休眠" as CFString, &token)
        return result == kIOReturnSuccess ? token : nil
    }, release: { IOPMAssertionRelease($0) == kIOReturnSuccess })
}

@MainActor
final class AwakeSession: ObservableObject {
    static let changed = Notification.Name("MacBento.AwakeChanged")
    private static let key = "power.preventIdle"
    private(set) static var current: AwakeSession?

    static var shared: AwakeSession {
        if let current { return current }
        let session = AwakeSession(defaults: .standard, power: .system, online: connectedDisplays)
        current = session
        session.refresh()
        return session
    }

    static func resumeIfNeeded() {
        if UserDefaults.standard.data(forKey: key) != nil { _ = shared }
    }

    private struct Rules: Codable, Equatable {
        var always = false
        var displays: [String: String] = [:]
    }

    struct Temporary: Equatable {
        let scope: AwakeScope
        let length: AwakeLength
        let deadline: ContinuousClock.Instant?
        let end: Date?
    }

    @Published private var rules: Rules
    @Published private(set) var temporary: Temporary?
    @Published private(set) var matched = Set<String>()
    @Published private(set) var active: AwakeScope?
    @Published private(set) var error: String?
    var always: Bool { rules.always }
    var displays: [String: String] { rules.displays }
    var hasRequests: Bool { active != nil || temporary != nil || rules != Rules() }
    var status: String { active.map { $0.rawValue + "防休眠中" } ?? "按系统设置休眠" }

    private let defaults: UserDefaults
    private let power: IdlePower
    private let online: () -> [String]
    private var timer: Task<Void, Never>?
    private var token: IOPMAssertionID?

    init(defaults: UserDefaults, power: IdlePower, online: @escaping () -> [String]) {
        self.defaults = defaults
        self.power = power
        self.online = online
        if let data = defaults.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(Rules.self, from: data) {
            rules = saved
        } else {
            rules = Rules()
        }
    }

    deinit { timer?.cancel() }

    // 镜像副屏也算在线。无需创建窗口或枚举显示模式。
    private static func connectedDisplays() -> [String] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return [] }
        return ids.prefix(Int(count)).compactMap { DisplayCatalog.isOnline($0) ? DisplayCatalog.identity($0) : nil }
    }

    func setAlways(_ value: Bool) {
        rules.always = value
        save()
    }

    func setDisplay(_ uuid: String, name: String?) {
        guard UUID(uuidString: uuid) != nil else { return }
        rules.displays[uuid] = name
        save()
    }

    private func save() {
        if rules == Rules() { defaults.removeObject(forKey: Self.key) }
        else if let data = try? JSONEncoder().encode(rules) { defaults.set(data, forKey: Self.key) }
        refresh()
    }

    func start(_ scope: AwakeScope, for length: AwakeLength) {
        timer?.cancel()
        timer = nil
        let seconds = length.rawValue * 60
        let deadline = seconds > 0 ? ContinuousClock.now.advanced(by: .seconds(seconds)) : nil
        temporary = Temporary(scope: scope, length: length, deadline: deadline,
                              end: seconds > 0 ? Date.now.addingTimeInterval(Double(seconds)) : nil)
        if let deadline {
            timer = Task { [weak self] in
                do { try await Task.sleep(until: deadline, clock: .continuous) }
                catch { return }
                self?.expire(at: .now)
            }
        }
        refresh()
        if active == nil {
            timer?.cancel()
            timer = nil
            temporary = nil
        }
    }

    func expire(at now: ContinuousClock.Instant) {
        guard let deadline = temporary?.deadline, now >= deadline else { return }
        endTemporary()
    }

    func endTemporary() {
        timer?.cancel()
        timer = nil
        temporary = nil
        refresh()
    }

    func clear() {
        rules = Rules()
        defaults.removeObject(forKey: Self.key)
        endTemporary()
    }

    func shutdown() {
        timer?.cancel()
        timer = nil
        temporary = nil
        request(nil)
    }

    func refresh() {
        let targets = rules.displays
        if !targets.isEmpty {
            let ids = online()
            matched = Set(targets.keys.filter { uuid in ids.lazy.filter { $0 == uuid }.prefix(2).count == 1 })
        } else if !matched.isEmpty {
            matched.removeAll()
        }
        request(always || !matched.isEmpty ? .displays : temporary?.scope)
    }

    // MARK: - 各个来源共用一个系统请求。只有最后一个来源离开才允许恢复空闲睡眠。
    private func request(_ scope: AwakeScope?) {
        error = nil
        guard active != scope else { return }
        defer { NotificationCenter.default.post(name: Self.changed, object: self) }
        if let token {
            guard power.release(token) else {
                error = "系统未释放防休眠请求。请重试或退出 MacBento。"
                return
            }
            self.token = nil
            active = nil
        }
        guard let scope else { return }
        guard let value = power.acquire(scope) else {
            error = "系统未接受防休眠请求。"
            return
        }
        token = value
        active = scope
    }
}
