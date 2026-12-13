/**
 * [INPUT]: VirtualStore 提供会话所有权。VirtualProfile 核对设备与首选模式。DisplayTrial 仲裁显示变更。
 * [OUTPUT]: VirtualAutomation 读取或改变一条已存配置的连接，返回前核实系统状态。
 * [POS]: 快捷指令与手动操作共用连接。仅在请求执行期间等待回读，失败只清理自己建立的连接。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit

@MainActor
struct VirtualAutomation {
    enum State { case offline, starting, changed, otherMode, ready }

    let store: VirtualStore
    let state: (VirtualProfile, UInt32) -> State
    let canDisconnect: (UInt32) -> Bool

    static func system(_ store: VirtualStore) -> Self {
        Self(store: store, state: { profile, id in
            guard DisplayCatalog.isOnline(id) else { return .offline }
            guard profile.matchesDevice(id), AdvancedDisplayAPI.isVirtual(id) == true else { return .changed }
            guard let mode = CGDisplayCopyDisplayMode(id) else { return .starting }
            return DisplayMode(mode) == profile.preferredDisplayMode ? .ready : .otherMode
        }, canDisconnect: { id in
            CGDisplayIsInMirrorSet(id) == 0 && AdvancedDisplayAPI.hasVisibleDisplay(except: id)
        })
    }

    func connected(_ profile: VirtualProfile) throws -> Bool {
        guard store.profiles.contains(profile) else { throw targetChanged }
        guard let id = store.connections[profile.id]?.displayID else { return false }
        switch state(profile, id) {
        case .ready, .otherMode: return true
        case .offline, .starting, .changed: throw targetChanged
        }
    }

    func set(_ enabled: Bool, for profile: VirtualProfile) async throws {
        try Task.checkCancellation()
        guard try connected(profile) != enabled else { return }
        guard ColorController.current?.trialID == nil,
              (NSApp?.delegate as? DisplayDelegate)?.hasDisplayPreview != true,
              DisplayTrial.shared.reserve(.virtual) else { throw DisplayAdjustment.Issue.busy }
        defer { DisplayTrial.shared.release(.virtual) }
        if enabled { try await connect(profile) }
        else { try await disconnect(profile) }
    }

    // MARK: - 等待首选模式，防止后续快捷指令和首次切换争用同一桌面。
    private func connect(_ profile: VirtualProfile) async throws {
        let serial = profile.id
        autoreleasepool { store.connect(profile) }
        let ownsConnection = { [weak created = store.connections[serial]] in
            created != nil && store.connections[serial] === created
        }
        guard let id = store.connections[serial]?.displayID else {
            throw AdvancedDisplayError(store.failures[serial] ?? "无法建立虚拟屏连接。")
        }
        do {
            try await wait {
                guard ownsConnection() else { throw targetChanged }
                if let failure = store.failures[serial] { throw AdvancedDisplayError(failure) }
                switch state(profile, id) {
                case .ready: return true
                case .offline, .starting, .otherMode: return false
                case .changed: throw targetChanged
                }
            }
        } catch {
            if ownsConnection() { store.disconnect(serial) }
            throw error
        }
    }

    // 仅持有编号。保留连接对象会阻止系统移除虚拟屏。
    private func disconnect(_ profile: VirtualProfile) async throws {
        let serial = profile.id
        guard let id = store.connections[serial]?.displayID, canDisconnect(id) else {
            throw AdvancedDisplayError("请先退出镜像，并保留一块已唤醒的独立实体屏。")
        }
        autoreleasepool { store.disconnect(serial) }
        try await wait {
            guard store.connections[serial] == nil else { throw targetChanged }
            switch state(profile, id) {
            case .offline: return true
            case .changed: throw targetChanged
            case .ready, .starting, .otherMode: return false
            }
        }
    }

    private func wait(until verified: () throws -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        repeat {
            try Task.checkCancellation()
            if try verified() { return }
            try await Task.sleep(for: .milliseconds(100))
        } while ContinuousClock.now < deadline
        throw AdvancedDisplayError("未能在 5 秒内核实虚拟屏状态。请检查虚拟显示器页面。")
    }

    private var targetChanged: AdvancedDisplayError {
        AdvancedDisplayError("虚拟屏身份或连接已改变。请检查虚拟显示器页面。")
    }
}
