/**
 * [INPUT]: 接收亮度动作、当前桌面和按需读取的焦点窗口。Workspace 提供硬件读写操作。
 * [OUTPUT]: BrightnessTarget 区分通用与内屏按键，向音量键提供桌面定位。BacklightKeys 按设备合并不同步长的连按。
 * [POS]: 仅合并同一设备和同一量程的请求。组合亮度从已核实的双路读数起步，不推测手动位置。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics

enum BrightnessTarget: String, CaseIterable {
    case pointer, focus, main, all

    static let key = "shortcuts.brightnessTarget"
    var title: String {
        switch self {
        case .pointer: "鼠标所在屏幕"
        case .focus: "焦点窗口所在屏幕"
        case .main: "主屏幕"
        case .all: "所有可用屏幕"
        }
    }

    // 仅焦点模式、且实际存在多个桌面时查询窗口。不能用别的屏幕代替不可用的目标。
    func select(_ action: ShortcutAction, screens: [DisplayInfo], pointer: @autoclosure () -> CGDirectDisplayID?,
                focus: () -> CGRect?, bounds: (CGDirectDisplayID) -> CGRect) -> [DisplayInfo] {
        switch action.standardAction {
        case .panelUp, .panelDown: return screens.filter(\.builtIn)
        case .backlightUp, .backlightDown, .brighter, .dimmer, .combinedUp, .combinedDown: break
        default: return []
        }
        return displays(screens, pointer: pointer, focus: focus, bounds: bounds)
    }

    func displays(_ screens: [DisplayInfo], pointer: () -> CGDirectDisplayID?,
                  focus: () -> CGRect?, bounds: (CGDirectDisplayID) -> CGRect) -> [DisplayInfo] {
        switch self {
        case .pointer:
            let id = pointer()
            return screens.filter { $0.id == id }
        case .main: return screens.filter(\.primary)
        case .all: return screens
        case .focus:
            guard screens.count > 1 else { return screens }
            guard let frame = focus(),
                  let index = WindowTile.containing(frame, in: screens.map { bounds($0.id) }) else { return [] }
            return [screens[index]]
        }
    }
}

@MainActor
final class BacklightKeys {
    private struct Burst {
        let id: CGDirectDisplayID
        let options: BrightnessOptions?
        var deltas: [Double]
    }

    private var pending: [String: Burst] = [:]

    func adjustCombined(_ screen: DisplayInfo, delta: Double, options: BrightnessOptions,
                        read: () async throws -> BacklightSample, software: () -> Double,
                        write: (Double) async throws -> Void) async throws -> Double? {
        guard options.enabled else { throw AdvancedDisplayError("请先在概览启用组合亮度。") }
        return try await adjust(screen, delta: delta, options: options) {
            let sample = try await read()
            guard let level = sample.position(on: options.mapping, software: software()) else {
                throw AdvancedDisplayError("请先在概览移动组合亮度滑块。")
            }
            return level
        } write: { try await write($0) }
    }

    // MARK: - 读写期间保留按键顺序。到达边界后反向按键仍应生效。
    func adjust(_ screen: DisplayInfo, delta: Double, options: BrightnessOptions? = nil,
                read: () async throws -> Double,
                write: (Double) async throws -> Void) async throws -> Double? {
        let key = screen.uuid
        guard (-1...1).contains(delta) else { throw HardwareError.range }
        if let burst = pending[key] {
            guard burst.id == screen.id else { throw HardwareError.noDevice }
            guard burst.options == options else { throw AdvancedDisplayError("请等待上次亮度调节完成。") }
            pending[key]?.deltas.append(delta)
            return nil
        }
        pending[key] = Burst(id: screen.id, options: options, deltas: [delta])
        defer { pending[key] = nil }
        var level = try await read()
        guard (0...1).contains(level) else { throw HardwareError.range }
        while let steps = pending[key]?.deltas, !steps.isEmpty {
            pending[key]?.deltas = []
            let next = steps.reduce(level) { value, delta in
                min(1, max(0, value + delta))
            }
            if next != level {
                try await write(next)
                level = next
            }
        }
        return level
    }
}
