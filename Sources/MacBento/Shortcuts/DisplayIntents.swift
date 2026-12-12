/**
 * [INPUT]: 苹果快捷指令提供用户选定的屏幕或模式。DisplayHardware 读写背光，ModeCommand 和 SystemColorCommand 核验变更。
 * [OUTPUT]: 提供读取与设定背光、获取与切换显示模式、设置夜览和原彩显示的原生动作。
 * [POS]: 动作按需执行。只写用户指定的屏幕，背光不联动显示器组。现有试用期间不切换模式。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppIntents
import AppKit

struct ReadBrightnessIntent: AppIntent {
    static var title: LocalizedStringResource = "获取显示器硬件亮度"
    static var description = IntentDescription("返回当前背光百分比，范围为 0 至 100。")
    @Parameter(title: "显示器") var display: ShortcutDisplay

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<Double> {
        let screen = try display.resolve()
        let value = try await DisplayHardware.brightness(for: screen.id)
        guard DisplayCatalog.identity(screen.id) == screen.uuid else { throw HardwareError.noDevice }
        return .result(value: value * 100)
    }
}

struct SetBrightnessIntent: AppIntent {
    static var title: LocalizedStringResource = "设置显示器硬件亮度"
    static var description = IntentDescription("只设置选中屏幕的背光。返回屏幕实际报告的百分比。")
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: "显示器") var display: ShortcutDisplay
    @Parameter(title: "亮度百分比", inclusiveRange: (0, 100)) var percent: Int
    static var parameterSummary: some ParameterSummary {
        Summary("将 \(\.$display) 的硬件亮度设为 \(\.$percent)%")
    }

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<Double> {
        let screen = try display.resolve()
        let sample = try await BacklightSample.setVerified(Double(percent) / 100, isCurrent: {
            DisplayCatalog.isOnline(screen.id) && DisplayCatalog.identity(screen.id) == screen.uuid
        }, read: {
            try await DisplayHardware.backlight(for: screen.id)
        }, write: { level in
            try await DisplayHardware.setLevel(level, feature: .brightness, for: screen.id, expectedUUID: screen.uuid)
        })
        return .result(value: sample.level * 100)
    }
}

struct ReadDisplayModeIntent: AppIntent {
    static var title: LocalizedStringResource = "获取当前显示模式"
    static var description = IntentDescription("把当前显示模式传给后续的切换动作，可以还原这块屏幕。")
    @Parameter(title: "显示器") var display: ShortcutDisplay

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<ShortcutMode> {
        let screen = try display.resolve()
        return .result(value: ShortcutMode(display: ShortcutDisplay(screen), mode: screen.current))
    }
}

struct SetDisplayModeIntent: AppIntent {
    static var title: LocalizedStringResource = "切换显示模式"
    static var description = IntentDescription("立即切换指定屏幕的分辨率和刷新率。核验成功后保留模式，失败时尝试还原。")
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: "显示模式") var configuration: ShortcutMode

    @MainActor func perform() async throws -> some IntentResult {
        guard (NSApp?.delegate as? DisplayDelegate)?.hasDisplayPreview != true else {
            throw AdvancedDisplayError("请先确认或还原正在试用的显示设置。")
        }
        let screen = try configuration.display.resolve()
        try Task.checkCancellation()
        try ModeCommand(exact: configuration.mode).apply(to: screen)
        return .result()
    }
}

struct SetNightShiftIntent: AppIntent {
    static var title: LocalizedStringResource = "设置夜览"
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: "开启夜览") var enabled: Bool

    func perform() async throws -> some IntentResult {
        _ = try await SystemColorCommand.write(.night, enabled ? 1 : 0).execute()
        return .result()
    }
}

struct SetTrueToneIntent: AppIntent {
    static var title: LocalizedStringResource = "设置原彩显示"
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: "开启原彩显示") var enabled: Bool

    func perform() async throws -> some IntentResult {
        _ = try await SystemColorCommand.write(.tone, enabled ? 1 : 0).execute()
        return .result()
    }
}
