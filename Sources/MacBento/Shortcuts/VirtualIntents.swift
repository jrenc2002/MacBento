/**
 * [INPUT]: VirtualStore 提供已存虚拟屏配置，VirtualAutomation 核对当前连接与实际桌面。
 * [OUTPUT]: ShortcutVirtualDisplay 支持按名称或序列号查找。两个动作读取和设置连接状态。
 * [POS]: 使用离线配置编号。每次执行时重新解析，拒绝同名替代。写入要求系统验证身份。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppIntents

struct ShortcutVirtualDisplay: AppEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "虚拟显示器")
    static var defaultQuery = VirtualDisplayQuery()
    let id: String
    let name: String
    let detail: String

    init(_ profile: VirtualProfile) {
        id = String(profile.id)
        name = profile.name
        detail = "\(profile.width) × \(profile.height) · \(id)"
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(detail)")
    }

    func resolve(in profiles: [VirtualProfile]) throws -> VirtualProfile {
        let matches = profiles.filter { String($0.id) == id }
        guard matches.count == 1, let profile = matches.first else {
            throw AdvancedDisplayError("虚拟屏配置已删除或编号重复。请重新选择。")
        }
        return profile
    }
}

struct VirtualDisplayQuery: EntityStringQuery {
    @MainActor func suggestedEntities() async throws -> [ShortcutVirtualDisplay] {
        VirtualStore.shared.profiles.map(ShortcutVirtualDisplay.init)
    }

    func entities(for identifiers: [String]) async throws -> [ShortcutVirtualDisplay] {
        let current = try await suggestedEntities()
        return identifiers.compactMap { id in current.first { $0.id == id } }
    }

    func entities(matching string: String) async throws -> [ShortcutVirtualDisplay] {
        try await suggestedEntities().filter {
            string.isEmpty || $0.name.localizedCaseInsensitiveContains(string)
                || $0.detail.localizedCaseInsensitiveContains(string)
        }
    }
}

struct ReadVirtualConnectionIntent: AppIntent {
    static var title: LocalizedStringResource = "获取虚拟屏连接状态"
    static var description = IntentDescription("检查 MacBento 中已保存的虚拟显示器是否在线。")
    @Parameter(title: "虚拟显示器") var display: ShortcutVirtualDisplay

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        let store = VirtualStore.shared
        let profile = try display.resolve(in: store.profiles)
        return .result(value: try VirtualAutomation.system(store).connected(profile))
    }
}

struct SetVirtualConnectionIntent: AppIntent {
    static var title: LocalizedStringResource = "设置虚拟屏连接"
    static var description = IntentDescription("连接或断开已保存的虚拟屏。断开时需保留一块已唤醒的独立实体屏。")
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: "虚拟显示器") var display: ShortcutVirtualDisplay
    @Parameter(title: "连接") var enabled: Bool

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        let store = VirtualStore.shared
        let profile = try display.resolve(in: store.profiles)
        try await VirtualAutomation.system(store).set(enabled, for: profile)
        return .result(value: enabled)
    }
}
