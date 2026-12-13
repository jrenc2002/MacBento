/**
 * [INPUT]: NSWorkspace 提供整机睡眠和唤醒。DisplayCatalog 枚举桌面。DisplayHardware 独占硬件队列。
 * [OUTPUT]: CECPowerSession 按 UUID 和 EDID 摘要保存联动方向。向电源控件提供规则与上次事件结果。
 * [POS]: 独立于模拟合盖和显示器睡眠。没有规则时注销全部监听。启动、插拔和授权时不发送电视指令。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import Combine

enum CECPower: UInt8, Codable, CaseIterable, Sendable {
    case wake = 0x04
    case standby = 0x36

    var title: String { self == .wake ? "唤醒" : "待机" }
}

struct CECPowerTarget: Codable, Equatable, Sendable {
    let uuid: String
    let digest: Data

    func verify(_ link: CECConnection, displayID: CGDirectDisplayID) throws {
        guard link.displayID == displayID, link.powerTarget == self else { throw CECError.changed }
    }
}

struct CECPowerRule: Codable, Identifiable, Equatable {
    let target: CECPowerTarget
    let name: String
    var actions: Set<CECPower>
    var id: String { target.uuid }

    var summary: String {
        CECPower.allCases.filter { actions.contains($0) }.map(\.title).joined(separator: "、")
    }

    var valid: Bool {
        UUID(uuidString: id) != nil && target.digest.count == 32 && !actions.isEmpty && !name.isEmpty
    }
}

// MARK: - 分开整机事件、桌面与硬件。测试不触碰系统通知中心或真实设备。
@MainActor
struct CECPowerIO {
    let center: NotificationCenter
    let desktops: () -> [DisplayInfo]
    let standby: (CGDirectDisplayID, CECPowerTarget) throws -> Void
    let settle: () async throws -> Void
    let wake: (CGDirectDisplayID, CECPowerTarget) async throws -> Void

    static var system: Self {
        Self(center: NSWorkspace.shared.notificationCenter,
             desktops: { DisplayCatalog.screens(includeModes: false).filter { !$0.builtIn } },
             standby: DisplayHardware.standbyBeforeSleep,
             settle: { try await Task.sleep(for: .seconds(1)) },
             wake: { id, target in
                 let link = try await DisplayHardware.cecConnection(for: id, expectedUUID: target.uuid)
                 try Task.checkCancellation()
                 try target.verify(link, displayID: id)
                 try await DisplayHardware.sendCEC(.power(.wake), to: link)
             })
    }
}

@MainActor
final class CECPowerSession: ObservableObject {
    private static let key = "cec.powerRules.v1"
    private(set) static var current: CECPowerSession?
    static var shared: CECPowerSession {
        if let current { return current }
        let session = CECPowerSession(defaults: .standard, io: .system)
        current = session
        return session
    }

    static func resumeIfNeeded() {
        #if arch(arm64)
        if needsLaunch(in: .standard) { _ = shared }
        #endif
    }

    static func needsLaunch(in defaults: UserDefaults) -> Bool {
        !load(defaults).isEmpty
    }

    private static func load(_ defaults: UserDefaults) -> [CECPowerRule] {
        guard let data = defaults.data(forKey: key),
              let rules = try? JSONDecoder().decode([CECPowerRule].self, from: data),
              rules.allSatisfy(\.valid), Set(rules.map(\.id)).count == rules.count else { return [] }
        return rules
    }

    @Published private(set) var rules: [CECPowerRule]
    @Published private(set) var status: String?
    private let defaults: UserDefaults
    private let io: CECPowerIO
    private var observers = [NSObjectProtocol]()
    private var asleep = false
    private var pending: CECPowerRule?
    private(set) var wakeTask: Task<Void, Never>?
    private var stopped = false
    var listening: Bool { !observers.isEmpty }

    init(defaults: UserDefaults, io: CECPowerIO) {
        self.defaults = defaults
        self.io = io
        rules = Self.load(defaults)
        updateObservers()
    }

    func rule(for uuid: String) -> CECPowerRule? { rules.first { $0.id == uuid } }

    // MARK: - 不让同 UUID 的新通道继承旧规则。不同签名须先移除旧绑定。
    func set(_ enabled: Bool, action: CECPower, target: CECPowerTarget, name: String) throws {
        guard !stopped else { throw CancellationError() }
        var rule = rule(for: target.uuid) ?? CECPowerRule(target: target, name: name, actions: [])
        guard rule.target == target else { throw CECError.changed }
        if enabled { rule.actions.insert(action) } else { rule.actions.remove(action) }
        let others = rules.filter { $0.id != rule.id }
        if rule.actions.isEmpty {
            if others.count != rules.count { save(others) }
            return
        }
        guard rule.valid else { throw CECError.display }
        save(others + [rule])
    }

    func remove(_ rule: CECPowerRule) {
        guard !stopped, rules.contains(rule) else { return }
        save(rules.filter { $0.id != rule.id })
    }

    private func save(_ next: [CECPowerRule]) {
        if next.isEmpty { defaults.removeObject(forKey: Self.key) }
        else if let data = try? JSONEncoder().encode(next) { defaults.set(data, forKey: Self.key) }
        else { return }
        cancelWake()
        status = nil
        rules = next
        updateObservers()
    }

    func shutdown() {
        stopped = true
        cancelWake()
        updateObservers()
    }

    private func updateObservers() {
        guard !stopped, !rules.isEmpty else {
            for observer in observers { io.center.removeObserver(observer) }
            observers.removeAll()
            asleep = false
            return
        }
        guard !listening else { return }
        let center = io.center
        observers = [
            center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.willSleep() }
            },
            center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.didWake() }
            }
        ]
    }

    private func cancelWake() {
        pending = nil
        wakeTask?.cancel()
        wakeTask = nil
    }

    private func external() throws -> DisplayInfo {
        let screens = io.desktops()
        guard screens.count == 1, let screen = screens.first, !screen.builtIn else { throw CECError.ambiguous }
        return screen
    }

    // MARK: - 休眠前锁定唯一目标。唤醒只执行同一周期的规则，不把命令转给刚接入的电视。
    private func willSleep() {
        guard listening, !asleep else { return }
        asleep = true
        cancelWake()
        do {
            let display = try external()
            guard let rule = rule(for: display.uuid) else { throw CECError.changed }
            if rule.actions.contains(.wake) { pending = rule }
            guard rule.actions.contains(.standby) else { return }
            try io.standby(display.id, rule.target)
            status = "已发送「\(rule.name)」待机请求。请在电视上核对。"
        } catch {
            pending = nil
            status = "本次联动已停止。\(error.localizedDescription)"
        }
    }

    private func didWake() {
        guard listening, asleep else { return }
        asleep = false
        guard let rule = pending else { return }
        pending = nil
        wakeTask = Task { [weak self, io] in
            do {
                try await io.settle()
                try Task.checkCancellation()
                guard let self, self.rules.contains(rule) else { return }
                let display = try self.external()
                guard display.uuid == rule.id else { throw CECError.changed }
                try await io.wake(display.id, rule.target)
                try Task.checkCancellation()
                self.status = "已发送「\(rule.name)」唤醒请求。请在电视上核对。"
            } catch {
                guard !Task.isCancelled else { return }
                self?.status = "本次联动已停止。\(error.localizedDescription)"
            }
            if !Task.isCancelled { self?.wakeTask = nil }
        }
    }
}
