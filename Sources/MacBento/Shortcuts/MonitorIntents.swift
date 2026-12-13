/**
 * [INPUT]: ShortcutDisplay 按 UUID 匹配屏幕。DisplayHardware 串行访问显示器的 DDC/CI 音量、静音或对比度。
 * [OUTPUT]: ShortcutMonitor 仅列出独立、已唤醒的外接实体屏。六个动作每次读取或设置一项，返回硬件读数。
 * [POS]: 苹果快捷指令的独立硬件通道。不改变系统音频设备，不向组内其他屏幕发送命令。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppIntents
import CoreGraphics

struct ShortcutMonitor: AppEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "外接显示器")
    static var defaultQuery = MonitorEntityQuery()

    private let display: ShortcutDisplay
    var id: String { display.id }
    var displayRepresentation: DisplayRepresentation { display.displayRepresentation }

    init(_ screen: DisplayInfo) { display = ShortcutDisplay(screen) }

    @MainActor static func eligible(_ id: UInt32) -> Bool {
        CGDisplayIsActive(id) == 1 && CGDisplayIsAsleep(id) == 0 && CGDisplayIsInMirrorSet(id) == 0
            && AdvancedDisplayAPI.isVirtual(id) == false
    }

    static func choices(_ screens: [DisplayInfo], eligible: (UInt32) -> Bool) -> [Self] {
        ShortcutDisplay.distinct(screens).filter { !$0.builtIn && eligible($0.id) }.map(Self.init)
    }

    func matches(_ text: String) -> Bool {
        text.isEmpty || display.name.localizedCaseInsensitiveContains(text)
            || display.detail.localizedCaseInsensitiveContains(text)
    }

    @MainActor func resolve(in screens: [DisplayInfo], eligible: (UInt32) -> Bool) throws -> DisplayInfo {
        let screen = try display.resolve(in: screens)
        guard !screen.builtIn, eligible(screen.id) else { throw HardwareError.unavailable }
        return screen
    }

    @MainActor func perform(_ command: MonitorCommand) async throws -> DDCReading {
        try Task.checkCancellation()
        let screen = try resolve(in: DisplayCatalog.screens(includeModes: false), eligible: Self.eligible)
        let result = try await DisplayHardware.monitor(command, on: screen)
        try Task.checkCancellation()
        guard try resolve(in: DisplayCatalog.screens(includeModes: false), eligible: Self.eligible).id == screen.id
        else { throw HardwareError.noDevice }
        return result
    }

    @MainActor func percentage(_ command: MonitorCommand) async throws -> Double {
        guard let level = try await perform(command).fraction else { throw HardwareError.unsupported }
        return level * 100
    }
}

struct MonitorEntityQuery: EntityStringQuery {
    @MainActor func suggestedEntities() async throws -> [ShortcutMonitor] {
        ShortcutMonitor.choices(DisplayCatalog.screens(includeModes: false), eligible: ShortcutMonitor.eligible)
    }

    func entities(for identifiers: [String]) async throws -> [ShortcutMonitor] {
        let current = try await suggestedEntities()
        return identifiers.compactMap { id in current.first { $0.id == id } }
    }

    func entities(matching string: String) async throws -> [ShortcutMonitor] {
        try await suggestedEntities().filter { $0.matches(string) }
    }
}

struct ReadMonitorVolumeIntent: AppIntent {
    static var title: LocalizedStringResource = "获取外接显示器音量"
    static var description = IntentDescription("通过 DDC/CI 读取单台显示器的音量百分比。不改变 Mac 的声音输出设备。")
    @Parameter(title: "外接显示器") var monitor: ShortcutMonitor

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<Double> {
        .result(value: try await monitor.percentage(.volume(nil)))
    }
}

struct SetMonitorVolumeIntent: AppIntent {
    static var title: LocalizedStringResource = "设置外接显示器音量"
    static var description = IntentDescription("通过 DDC/CI 设置并核对单台显示器的音量百分比。不改变 Mac 的声音输出设备。")
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: "外接显示器") var monitor: ShortcutMonitor
    @Parameter(title: "音量百分比", inclusiveRange: (0, 100)) var percent: Double

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<Double> {
        .result(value: try await monitor.percentage(.volume(percent)))
    }
}

struct ReadMonitorContrastIntent: AppIntent {
    static var title: LocalizedStringResource = "获取外接显示器对比度"
    static var description = IntentDescription("通过 DDC/CI 读取单台显示器的对比度百分比。不联动其他显示器。")
    @Parameter(title: "外接显示器") var monitor: ShortcutMonitor

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<Double> {
        .result(value: try await monitor.percentage(.contrast(nil)))
    }
}

struct SetMonitorContrastIntent: AppIntent {
    static var title: LocalizedStringResource = "设置外接显示器对比度"
    static var description = IntentDescription("通过 DDC/CI 设置并核对单台显示器的对比度百分比。不联动其他显示器。")
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: "外接显示器") var monitor: ShortcutMonitor
    @Parameter(title: "对比度百分比", inclusiveRange: (0, 100)) var percent: Double

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<Double> {
        .result(value: try await monitor.percentage(.contrast(percent)))
    }
}

struct ReadMonitorMuteIntent: AppIntent {
    static var title: LocalizedStringResource = "获取外接显示器静音状态"
    static var description = IntentDescription("通过 DDC/CI 读取单台显示器的静音状态。不改变 Mac 的声音输出设备。")
    @Parameter(title: "外接显示器") var monitor: ShortcutMonitor

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        .result(value: try await monitor.perform(.mute(nil)).current == 1)
    }
}

struct SetMonitorMuteIntent: AppIntent {
    static var title: LocalizedStringResource = "设置外接显示器静音状态"
    static var description = IntentDescription("通过 DDC/CI 设置并核对单台显示器的静音状态。不改变 Mac 的声音输出设备。")
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: "外接显示器") var monitor: ShortcutMonitor
    @Parameter(title: "静音") var muted: Bool

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        .result(value: try await monitor.perform(.mute(muted)).current == 1)
    }
}
