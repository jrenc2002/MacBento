/**
 * [INPUT]: 接收硬件亮度动作、当前桌面和由 Workspace 提供的硬件读写操作。
 * [OUTPUT]: BacklightKeys 按设备合并连按。内建屏缺席时不把按键交给外接屏。
 * [POS]: 快捷键层保管待执行步数。硬件调用仍经过原有的串行队列与分组同步。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics

@MainActor
final class BacklightKeys {
    private var pending: [String: [Bool]] = [:]

    static func target(_ action: ShortcutAction, screens: [DisplayInfo],
                       pointer: CGDirectDisplayID?) -> DisplayInfo? {
        switch action {
        case .panelUp, .panelDown: screens.first(where: \.builtIn)
        case .backlightUp, .backlightDown: screens.first { $0.id == pointer }
        default: nil
        }
    }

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
