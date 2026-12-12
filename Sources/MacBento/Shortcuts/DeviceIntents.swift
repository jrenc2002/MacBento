/**
 * [INPUT]: LidReading 按需获取铰链角度与合盖状态，BatterySnapshot 提供一次电量快照。
 * [OUTPUT]: 苹果快捷指令可读取角度、合盖布尔值或电量百分比，缺测时返回错误。
 * [POS]: 独立的只读动作。不启动合盖控制器、定时监测或显示器睡眠请求。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppIntents
import Foundation

struct ReadHingeAngleIntent: AppIntent {
    static var title: LocalizedStringResource = "获取 Mac 铰链角度"
    static var description = IntentDescription("以度为单位读取内建铰链。0° 表示合盖。")

    func perform() async throws -> some IntentResult & ReturnsValue<Int> {
        guard let angle = LidReading.read().angle else { throw LidCommand.Unavailable.angle }
        return .result(value: angle)
    }
}

struct ReadLidClosedIntent: AppIntent {
    static var title: LocalizedStringResource = "判断 Mac 是否合盖"
    static var description = IntentDescription("优先使用铰链角度。状态未知时停止，不改变显示器或睡眠设置。")

    func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        guard let closed = LidReading.read().closed else { throw LidCommand.Unavailable.closed }
        return .result(value: closed)
    }
}

struct ReadBatteryPercentIntent: AppIntent {
    static var title: LocalizedStringResource = "获取 Mac 电池电量"
    static var description = IntentDescription("返回内建电池的百分比，范围为 0 至 100。")

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<Int> {
        guard let percent = BatterySnapshot.current.percent else {
            throw AdvancedDisplayError("未读到内建电池电量。")
        }
        return .result(value: percent)
    }
}
