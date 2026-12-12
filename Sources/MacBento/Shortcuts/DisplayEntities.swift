/**
 * [INPUT]: DisplayCatalog 提供活动桌面和系统模式。DisplayTarget 按系统 UUID 重查唯一设备。
 * [OUTPUT]: ShortcutDisplay 和 ShortcutMode 为苹果快捷指令提供可搜索、可重新定位的屏幕与模式。
 * [POS]: 系统只持有稳定标识。重连后按当前桌面重建选项，绝不按旧编号、同名设备或默认主屏猜测目标。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppIntents
import Foundation

struct ShortcutDisplay: AppEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "显示器")
    static var defaultQuery = DisplayEntityQuery()

    let id: String
    let name: String
    let detail: String

    init(_ screen: DisplayInfo) {
        id = screen.uuid
        name = screen.name
        let role = screen.primary ? "主屏" : (screen.builtIn ? "内建屏" : "扩展屏")
        detail = "\(role) · \(screen.current.size) · \(id.suffix(6))"
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(detail)")
    }

    static func distinct(_ screens: [DisplayInfo]) -> [DisplayInfo] {
        let byUUID = Dictionary(grouping: screens) { $0.uuid.lowercased() }
        return screens.filter { !$0.uuid.isEmpty && byUUID[$0.uuid.lowercased()]?.count == 1 }
    }

    @MainActor func resolve(in screens: [DisplayInfo]) throws -> DisplayInfo {
        try DisplayTarget.uuid(id).select(screens, requireUnique: true)[0]
    }

    @MainActor func resolve() throws -> DisplayInfo {
        try resolve(in: DisplayCatalog.screens(includeModes: false))
    }
}

struct DisplayEntityQuery: EntityStringQuery {
    @MainActor func suggestedEntities() async throws -> [ShortcutDisplay] {
        ShortcutDisplay.distinct(DisplayCatalog.screens(includeModes: false)).map(ShortcutDisplay.init)
    }

    func entities(for identifiers: [String]) async throws -> [ShortcutDisplay] {
        let current = try await suggestedEntities()
        return identifiers.compactMap { id in current.first { $0.id == id } }
    }

    func entities(matching string: String) async throws -> [ShortcutDisplay] {
        try await suggestedEntities().filter {
            string.isEmpty || $0.name.localizedCaseInsensitiveContains(string)
                || $0.detail.localizedCaseInsensitiveContains(string)
        }
    }
}

// MARK: - 模式标识含设备、桌面尺寸、渲染像素和毫赫兹。相同分辨率可对应不同档位。
struct ShortcutMode: AppEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "显示模式")
    static var defaultQuery = ModeEntityQuery()

    let display: ShortcutDisplay
    let mode: DisplayMode
    var id: String { display.id + "/" + mode.id }
    private var title: String { mode.title + " · " + mode.rate }
    private var detail: String { "\(display.name) · \(mode.pixels) · \(display.id.suffix(6))" }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(detail)")
    }

    func matches(_ text: String) -> Bool {
        let fields = "\(title) \(detail) \(mode.width)x\(mode.height)"
        return text.split(whereSeparator: \.isWhitespace).allSatisfy {
            fields.localizedCaseInsensitiveContains(String($0))
        }
    }

    static func choices(_ screens: [DisplayInfo]) -> [Self] {
        ShortcutDisplay.distinct(screens).flatMap { screen in
            let display = ShortcutDisplay(screen)
            let ordered = [screen.current] + screen.modes.filter { $0 != screen.current }
            return ordered.map { Self(display: display, mode: $0) }
        }
    }
}

struct ModeEntityQuery: EntityStringQuery {
    @MainActor func suggestedEntities() async throws -> [ShortcutMode] {
        ShortcutMode.choices(DisplayCatalog.screens())
    }

    func entities(for identifiers: [String]) async throws -> [ShortcutMode] {
        let current = try await suggestedEntities()
        let byID = Dictionary(current.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return identifiers.compactMap { byID[$0] }
    }

    func entities(matching string: String) async throws -> [ShortcutMode] {
        try await suggestedEntities().filter { $0.matches(string) }
    }
}
