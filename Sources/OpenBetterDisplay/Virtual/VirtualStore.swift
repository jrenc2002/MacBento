/**
 * [INPUT]: 依赖 UserDefaults 保存屏幕参数，依赖 VirtualBridge 创建系统连接。
 * [OUTPUT]: VirtualStore 向面板提供配置、连接状态和每台屏幕的失败原因。
 * [POS]: 主线程持有连接。配置的序列号跨启动保留，系统分配的屏幕编号只在本次连接有效。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Combine
import Foundation
import VirtualBridge

// MARK: - 界面以逻辑尺寸描述桌面。系统桥接层只放大一次渲染尺寸。

struct VirtualProfile: Identifiable, Codable, Equatable {
    let id: UInt32
    var name: String
    var width: UInt32 = 1920
    var height: UInt32 = 1080
    var hiDPI = true
    var refreshRate: Double = 60
    var restoreOnLaunch = false

    var scale: UInt32 { hiDPI ? 2 : 1 }

    var problem: String? {
        if id == 0 { return "序列号无效。请重新添加。"}
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "请输入名称。" }
        let maximum = 16384 / scale
        guard (200...maximum).contains(width), (200...maximum).contains(height) else {
            return "宽度和高度须在 200 至 \(maximum) 之间。"
        }
        guard (1...240).contains(refreshRate) else { return "刷新率须在 1 至 240 Hz 之间。" }
        return nil
    }

    var pixels: String {
        "\(UInt64(width) * UInt64(scale)) × \(UInt64(height) * UInt64(scale))"
    }
}

protocol VirtualConnection: AnyObject {
    var displayID: UInt32 { get }
}

extension OBDVirtualConnection: VirtualConnection {}

// MARK: - 配置可以离线编辑。连接失败保留参数，供用户修正。

@MainActor
final class VirtualStore: ObservableObject {
    static let shared = VirtualStore(defaults: .standard) { profile in
        try OBDVirtualConnection(
            name: profile.name, serial: profile.id, width: profile.width, height: profile.height,
            hiDPI: profile.hiDPI, refreshRate: profile.refreshRate
        )
    }

    @Published private(set) var profiles: [VirtualProfile]
    @Published private(set) var connections: [UInt32: VirtualConnection] = [:]
    @Published private(set) var failures: [UInt32: String] = [:]
    var supported: Bool { OBDVirtualConnection.available }

    private static let key = "virtualDisplays.v1"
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

    func restore() {
        for profile in profiles where profile.restoreOnLaunch { connect(profile) }
    }

    func draft() -> VirtualProfile {
        var id = UInt32.random(in: 1...UInt32.max)
        while profiles.contains(where: { $0.id == id }) { id = .random(in: 1...UInt32.max) }
        return VirtualProfile(id: id, name: "虚拟显示器 \(profiles.count + 1)")
    }

    func save(_ profile: VirtualProfile) {
        guard profile.problem == nil, connections[profile.id] == nil else { return }
        if let index = profiles.firstIndex(where: { $0.id == profile.id }) {
            profiles[index] = profile
        } else {
            profiles.append(profile)
        }
        failures[profile.id] = nil
        persist()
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

    func connect(_ profile: VirtualProfile) {
        guard connections[profile.id] == nil, profiles.contains(profile) else { return }
        failures[profile.id] = profile.problem
        guard profile.problem == nil else { return }
        do {
            connections[profile.id] = try makeConnection(profile)
        } catch {
            failures[profile.id] = error.localizedDescription
        }
    }

    func disconnect(_ id: UInt32) {
        connections[id] = nil
        failures[id] = nil
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(profiles) {
            defaults.set(data, forKey: Self.key)
        }
    }
}
