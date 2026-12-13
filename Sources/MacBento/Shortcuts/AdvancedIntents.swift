/**
 * [INPUT]: ShortcutDisplay 解析唯一桌面。AdvancedDisplayAPI 按当前身份读值。DisplayTrial 复核自动化切换。
 * [OUTPUT]: 苹果快捷指令可读取与设置 HDR 或屏幕方向。获取的角度能直接传回设置动作。
 * [POS]: Shortcuts 的单屏高级设置。仅读取时不创建试用控制器。写入要求系统验证身份。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppIntents

enum ShortcutRotation: String, AppEnum {
    case standard, quarter, half, threeQuarters

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "屏幕旋转角度")
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .standard: "0°", .quarter: "90°", .half: "180°", .threeQuarters: "270°"
    ]

    var degrees: Int32 {
        switch self {
        case .standard: 0
        case .quarter: 90
        case .half: 180
        case .threeQuarters: 270
        }
    }

    static func decode(_ value: AdvancedSetting) throws -> Self {
        guard case .rotation(let degrees) = value, let result = allCases.first(where: { $0.degrees == degrees })
        else { throw DisplayAdjustment.Issue.unavailable }
        return result
    }
}

private extension ShortcutDisplay {
    @MainActor func current(_ control: AdvancedSetting) throws -> AdvancedSetting {
        let screen = try resolve()
        let target = DisplayEndpoint(id: screen.id, uuid: screen.uuid, name: screen.name)
        guard let value = AdvancedDisplayAPI.current(control, on: target) else {
            throw DisplayAdjustment.Issue.unavailable
        }
        guard try resolve().id == screen.id else { throw DisplayAdjustment.Issue.changed }
        return value
    }
}

struct ReadHDRIntent: AppIntent {
    static var title: LocalizedStringResource = "获取显示器 HDR 状态"
    static var description = IntentDescription("返回选中显示器的 HDR 开关状态。不支持 HDR 时返回错误。")
    @Parameter(title: "显示器") var display: ShortcutDisplay

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        guard case .hdr(let enabled) = try display.current(.hdr(false)) else {
            throw DisplayAdjustment.Issue.unavailable
        }
        return .result(value: enabled)
    }
}

struct SetHDRIntent: AppIntent {
    static var title: LocalizedStringResource = "设置显示器 HDR"
    static var description = IntentDescription("立即切换指定屏幕的 HDR。返回核对后的状态。")
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: "显示器") var display: ShortcutDisplay
    @Parameter(title: "开启 HDR") var enabled: Bool

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        guard case .hdr(let result) = try await DisplayTrial.shared.automate(.hdr(enabled), on: display.resolve())
        else { throw DisplayAdjustment.Issue.unavailable }
        return .result(value: result)
    }
}

struct ReadRotationIntent: AppIntent {
    static var title: LocalizedStringResource = "获取显示器旋转角度"
    static var description = IntentDescription("可把当前角度传回设置动作，恢复屏幕方向。")
    @Parameter(title: "显示器") var display: ShortcutDisplay

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<ShortcutRotation> {
        .result(value: try ShortcutRotation.decode(display.current(.rotation(0))))
    }
}

struct SetRotationIntent: AppIntent {
    static var title: LocalizedStringResource = "设置显示器旋转角度"
    static var description = IntentDescription("立即切换到指定角度。返回核对后的屏幕方向。")
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: "显示器") var display: ShortcutDisplay
    @Parameter(title: "角度") var rotation: ShortcutRotation
    static var parameterSummary: some ParameterSummary {
        Summary("将 \(\.$display) 的旋转角度设为 \(\.$rotation)")
    }

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<ShortcutRotation> {
        let change = DisplayAdjustment.rotation(rotation.degrees, offset: false)
        let result = try await DisplayTrial.shared.automate(change, on: display.resolve())
        return .result(value: try ShortcutRotation.decode(result))
    }
}
