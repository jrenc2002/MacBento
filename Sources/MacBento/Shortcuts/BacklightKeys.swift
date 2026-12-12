/**
 * [INPUT]: 接收亮度动作、当前桌面和按需读取的焦点窗口。Workspace 提供硬件读写操作。
 * [OUTPUT]: BrightnessTarget 选定硬件和软件亮度目标。BacklightKeys 按设备合并连按。
 * [POS]: 快捷键层保管待执行步数。硬件调用仍经过原有的串行队列与分组同步。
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
        switch action {
        case .panelUp, .panelDown: return screens.filter(\.builtIn)
        case .backlightUp, .backlightDown, .brighter, .dimmer: break
        default: return []
        }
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
    private var pending: [String: [Bool]] = [:]

    // MARK: - 读写期间保留按键顺序。到达边界后反向按键仍应生效。
    func adjust(_ screen: DisplayInfo, up: Bool, read: () async throws -> Double,
                write: (Double) async throws -> Void) async throws -> Double? {
        let key = screen.uuid
        if pending[key] != nil {
            pending[key]?.append(up)
            return nil
        }
        pending[key] = [up]
        defer { pending[key] = nil }
        var level = try await read()
        guard (0...1).contains(level) else { throw HardwareError.range }
        while let steps = pending[key], !steps.isEmpty {
            pending[key] = []
            let next = steps.reduce(level) { value, increase in
                min(1, max(0, value + (increase ? 0.0625 : -0.0625)))
            }
            if next != level {
                try await write(next)
                level = next
            }
        }
        return level
    }
}
