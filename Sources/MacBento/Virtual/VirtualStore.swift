/**
 * [INPUT]: Workspace 推送快照。AdvancedDisplayAPI 识别实体屏。VirtualBridge 接收模式和毫米尺寸。
 * [OUTPUT]: VirtualStore 为新配置和副本分配序列号。向面板提供配置、在线实体屏、连接来源和首选模式失败原因。
 * [POS]: 仅在关联条件变化时执行规则。条件失效时只释放该规则建立的连接。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Combine
import Foundation
import VirtualBridge

// MARK: - 配置可以离线编辑。连接失败保留参数，供用户修正。

@MainActor
final class VirtualStore: ObservableObject {
    static let shared = VirtualStore(defaults: .standard)

    convenience init(defaults: UserDefaults) {
        self.init(defaults: defaults, connect: Self.connectSystem)
    }

    private static func connectSystem(_ profile: VirtualProfile) throws -> VirtualConnection {
        guard let size = profile.physicalSize else { throw CocoaError(.validationMissingMandatoryProperty) }
        let modes = profile.modes.map {
            MBTVirtualMode(width: $0.width, height: $0.height, refreshRate: $0.refreshRate)
        }
        return try MBTVirtualConnection(name: profile.name, serial: profile.id, modes: modes,
                                        hiDPI: profile.hiDPI, millimeters: size.millimeters)
    }

    @Published private(set) var profiles: [VirtualProfile]
    @Published private(set) var connections: [UInt32: VirtualConnection] = [:]
    @Published private(set) var failures: [UInt32: String] = [:]
    @Published private(set) var physicalScreens: [String: String] = [:]
    @Published private(set) var automaticConnections = Set<UInt32>()
    var supported: Bool { MBTVirtualConnection.available }

    static let key = "virtualDisplays.v1"
    static func needsLaunch(in defaults: UserDefaults) -> Bool {
        guard let data = defaults.data(forKey: key) else { return false }
        guard let saved = try? JSONDecoder().decode([VirtualProfile].self, from: data) else { return true }
        return saved.contains { $0.restoreOnLaunch || $0.link.configured }
    }

    private let defaults: UserDefaults
    private let makeConnection: (VirtualProfile) throws -> VirtualConnection

    init(defaults: UserDefaults, connect: @escaping (VirtualProfile) throws -> VirtualConnection) {
        self.defaults = defaults
        makeConnection = connect
        let data = defaults.data(forKey: Self.key) ?? Data()
        let saved = (try? JSONDecoder().decode([VirtualProfile].self, from: data)) ?? []
        var ids = Set<UInt32>()
        profiles = saved.filter { ids.insert($0.id).inserted }
    }

    func restore(screens: [DisplayInfo] = []) {
        update(screens: screens)
        for profile in profiles where !profile.link.configured && profile.restoreOnLaunch { connect(profile) }
    }

    // MARK: - 条件从不满足变为满足时只尝试一次。失败或手动断开后，重复通知不会重连。

    func update(screens: [DisplayInfo]) {
        let virtualIDs = Set(connections.values.map(\.displayID))
        var online: [String: String] = [:]
        for screen in screens where !virtualIDs.contains(screen.id) {
            if screen.builtIn || AdvancedDisplayAPI.signalPath(screen.id) != nil {
                online[screen.uuid] = screen.name
            }
        }
        let previous = physicalScreens
        guard online != previous else { return }
        physicalScreens = online
        for profile in profiles where profile.link.configured {
            let matches = profile.link.matches(online)
            guard matches != profile.link.matches(previous) else { continue }
            if matches {
                connect(profile, automatic: true)
            } else if automaticConnections.contains(profile.id) {
                disconnect(profile.id)
            }
        }
    }

    private func newID(excluding source: UInt32? = nil) -> UInt32 {
        var id = UInt32.random(in: 1...UInt32.max)
        while id == source || profiles.contains(where: { $0.id == id }) { id = .random(in: 1...UInt32.max) }
        return id
    }

    func draft() -> VirtualProfile {
        VirtualProfile(id: newID(), name: "虚拟显示器 \(profiles.count + 1)")
    }

    func copyDraft(of source: VirtualProfile) -> VirtualDraft {
        VirtualDraft(copying: source, id: newID(excluding: source.id), among: profiles)
    }

    func save(_ profile: VirtualProfile, connectManually: Bool = false) {
        guard profile.problem == nil, connections[profile.id] == nil else { return }
        if let index = profiles.firstIndex(where: { $0.id == profile.id }) {
            profiles[index] = profile
        } else {
            profiles.append(profile)
        }
        failures[profile.id] = nil
        persist()
        if connectManually {
            connect(profile)
        } else if profile.link.matches(physicalScreens) {
            connect(profile, automatic: true)
        }
    }

    func setRestore(_ enabled: Bool, for id: UInt32) {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        profiles[index].restoreOnLaunch = enabled
        persist()
    }

    func remove(_ id: UInt32) {
        disconnect(id)
        profiles.removeAll { $0.id == id }
        persist()
    }

    func connect(_ profile: VirtualProfile, automatic: Bool = false) {
        guard profiles.contains(profile) else { return }
        if !automatic, automaticConnections.contains(profile.id) {
            automaticConnections.remove(profile.id)
        }
        guard connections[profile.id] == nil else { return }
        failures[profile.id] = profile.problem
        guard profile.problem == nil else { return }
        do {
            let connection = try makeConnection(profile)
            connections[profile.id] = connection
            if automatic { automaticConnections.insert(profile.id) }
            connection.start(profile) { [weak self, weak connection] message in
                guard let self, let connection, self.connections[profile.id] === connection else { return }
                self.failures[profile.id] = message
            }
        } catch {
            failures[profile.id] = error.localizedDescription
        }
    }

    func disconnect(_ id: UInt32) {
        automaticConnections.remove(id)
        connections[id] = nil
        failures[id] = nil
    }

    private func persist() {
        if profiles.isEmpty {
            defaults.removeObject(forKey: Self.key)
        } else if let data = try? JSONEncoder().encode(profiles) {
            defaults.set(data, forKey: Self.key)
        }
    }
}
