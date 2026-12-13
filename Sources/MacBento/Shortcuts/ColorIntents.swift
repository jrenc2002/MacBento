/**
 * [INPUT]: 苹果快捷指令提供屏幕或预设。ColorPresetStore 读取本地名称。ColorController 复核身份并调节画面。
 * [OUTPUT]: 六个原生动作读取与设定软件调光、调色开关，按屏应用及撤销色彩预设。
 * [POS]: 仅调整所选独立桌面，不走硬件和分组。按设备与名称重新查找预设，不向系统动作清单写入曲线。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppIntents
import AppKit

struct ShortcutColorPreset: AppEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "屏幕色彩预设")
    static var defaultQuery = ColorPresetQuery()

    let display: ShortcutDisplay
    let name: String
    var id: String { display.id.uppercased() + "/" + name.lowercased().precomposedStringWithCanonicalMapping }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(display.name) · \(display.id.suffix(6))")
    }

    static func choices(_ desktops: [DisplayInfo], defaults: UserDefaults = .standard) -> [Self] {
        ShortcutDisplay.distinct(desktops).flatMap { screen -> [Self] in
            let store = ColorPresetStore(displayUUID: screen.uuid, defaults: defaults)
            guard let records = try? store.read() else { return [] }
            let display = ShortcutDisplay(screen)
            return records.map { Self(display: display, name: $0.name) }
        }
    }

    func matches(_ text: String) -> Bool {
        let fields = "\(name) \(display.name) \(display.id)"
        return text.split(whereSeparator: \.isWhitespace).allSatisfy {
            fields.localizedCaseInsensitiveContains(String($0))
        }
    }

    // MARK: - 在执行时重新定位原屏幕和同名预设，避免重复使用编辑指令时的旧编号和曲线。
    @MainActor func resolve(in desktops: [DisplayInfo], defaults: UserDefaults = .standard) throws
        -> (DisplayInfo, ColorPresetValues) {
        let screen = try display.resolve(in: desktops)
        let records = try ColorPresetStore(displayUUID: screen.uuid, defaults: defaults).read()
        guard let record = records.first(where: { $0.id == name.lowercased() }) else {
            throw ColorPresetIssue.changed
        }
        return (screen, record.values)
    }
}

struct ColorPresetQuery: EntityStringQuery {
    @MainActor func suggestedEntities() async throws -> [ShortcutColorPreset] {
        ShortcutColorPreset.choices(DisplayCatalog.screens(includeModes: false))
    }

    func entities(for identifiers: [String]) async throws -> [ShortcutColorPreset] {
        let presets = try await suggestedEntities()
        return identifiers.compactMap { id in presets.first { $0.id == id } }
    }

    func entities(matching string: String) async throws -> [ShortcutColorPreset] {
        try await suggestedEntities().filter { $0.matches(string) }
    }
}

@MainActor
private enum ColorAction {
    static func validate() throws {
        try Task.checkCancellation()
        guard (NSApp?.delegate as? DisplayDelegate)?.hasDisplayPreview != true else {
            throw AdvancedDisplayError("请先确认或还原正在试用的显示设置。")
        }
    }

    static func settings(_ display: ShortcutDisplay) throws -> (DisplayInfo, ColorPresetValues) {
        try validate()
        let screen = try display.resolve()
        let values = try ColorController.shared.presetValues(for: screen.id, uuid: screen.uuid)
        return (screen, values)
    }
}

struct ReadSoftwareBrightnessIntent: AppIntent {
    static var title: LocalizedStringResource = "获取显示器软件亮度"
    static var description = IntentDescription("返回 MacBento 当前软件调光百分比，100 表示没有额外调暗。")
    @Parameter(title: "显示器") var display: ShortcutDisplay

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<Double> {
        let (_, values) = try ColorAction.settings(display)
        return .result(value: values.brightness * 100)
    }
}

struct SetSoftwareBrightnessIntent: AppIntent {
    static var title: LocalizedStringResource = "设置显示器软件亮度"
    static var description = IntentDescription("只调整所选屏幕的调光遮罩。0 仍保留一成画面，100 移除遮罩。")
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: "显示器") var display: ShortcutDisplay
    @Parameter(title: "软件亮度百分比", inclusiveRange: (0, 100)) var percent: Double
    static var parameterSummary: some ParameterSummary {
        Summary("将 \(\.$display) 的软件亮度设为 \(\.$percent)%")
    }

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<Double> {
        guard (0...100).contains(percent) else { throw HardwareError.range }
        let (screen, _) = try ColorAction.settings(display)
        let controller = ColorController.shared
        controller.setBrightness(percent / 100, for: screen.id)
        let result = try controller.presetValues(for: screen.id, uuid: screen.uuid)
        guard result.brightness == percent / 100 else { throw HardwareError.writeFailed }
        return .result(value: result.brightness * 100)
    }
}

struct ReadToneEnabledIntent: AppIntent {
    static var title: LocalizedStringResource = "获取显示器调色开关"
    static var description = IntentDescription("返回 MacBento 是否允许此屏幕的调色曲线生效。")
    @Parameter(title: "显示器") var display: ShortcutDisplay

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        let (screen, _) = try ColorAction.settings(display)
        return .result(value: !ColorController.shared.isSuspended(for: screen.id))
    }
}

struct SetToneEnabledIntent: AppIntent {
    static var title: LocalizedStringResource = "设置显示器调色开关"
    static var description = IntentDescription("暂停或继续调色。保留软件亮度与已调好的参数。")
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: "显示器") var display: ShortcutDisplay
    @Parameter(title: "启用调色") var enabled: Bool

    @MainActor func perform() async throws -> some IntentResult {
        let (screen, _) = try ColorAction.settings(display)
        guard ColorController.shared.setSuspended(!enabled, for: screen.id) else { throw ColorPresetIssue.write }
        return .result()
    }
}

struct ApplyColorPresetIntent: AppIntent {
    static var title: LocalizedStringResource = "应用屏幕色彩预设"
    static var description = IntentDescription("使用指定屏幕的同名预设。调色暂停时只立即应用软件亮度。")
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: "色彩预设") var preset: ShortcutColorPreset

    @MainActor func perform() async throws -> some IntentResult {
        try ColorAction.validate()
        let (screen, values) = try preset.resolve(in: DisplayCatalog.screens(includeModes: false))
        try ColorController.shared.changePreset(.apply(values), for: screen.id, uuid: screen.uuid)
        return .result()
    }
}

struct UndoColorPresetIntent: AppIntent {
    static var title: LocalizedStringResource = "撤销屏幕色彩预设"
    static var description = IntentDescription("还原最近一次应用预设前的参数。修改参数或退出后撤销点失效。")
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: "显示器") var display: ShortcutDisplay

    @MainActor func perform() async throws -> some IntentResult {
        try ColorAction.validate()
        let screen = try display.resolve()
        let controller = ColorController.shared
        guard controller.canUndoPreset(for: screen.id) else {
            throw AdvancedDisplayError("此屏幕没有可以撤销的色彩预设。")
        }
        try controller.changePreset(.undo, for: screen.id, uuid: screen.uuid)
        return .result()
    }
}
