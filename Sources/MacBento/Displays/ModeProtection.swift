/**
 * [INPUT]: 屏幕 UUID、当前模式及可选模式。用户独立选择分辨率、刷新率、旋转与 HDR。
 * [OUTPUT]: ModeProtection 精确匹配尺寸与毫赫兹。画面保护由 AdvancedProtection 扩展。ModePreferences 按屏读写已启用的项目。
 * [POS]: 保护规则独立于系统写入。窗口确认、命令行和苹果快捷指令共用同一份用户选择。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct ModeProtection: Codable, Equatable {
    var resolution: DisplayMode?
    var milliHz: Int?
    var rotation: Int32?
    var hdr: Bool?
    var protectsMode: Bool { resolution != nil || milliHz != nil }
    var protectsAppearance: Bool { rotation != nil || hdr != nil }
    var enabled: Bool { protectsMode || protectsAppearance }

    var withoutMode: Self { Self(rotation: rotation, hdr: hdr) }

    func updating(_ mode: DisplayMode) -> Self {
        // 同一分辨率的不同刷新率不影响分辨率保护。保留原始记录，界面不会误报尺寸缺失。
        Self(resolution: resolution.map { $0.sameScale(as: mode) ? $0 : mode },
             milliHz: milliHz == nil ? nil : mode.milliHz, rotation: rotation, hdr: hdr)
    }

    // 保留未保护的维度。找不到精确组合时不改用相邻值，也不把系统报告的自动刷新率当成 60 Hz。
    func target(on screen: DisplayInfo) -> DisplayMode? {
        let scale = resolution ?? screen.current
        let frequency = milliHz ?? screen.current.milliHz
        guard protectsMode, !screen.current.sameScale(as: scale) || screen.current.milliHz != frequency else { return nil }
        return screen.modes.first { $0.sameScale(as: scale) && $0.milliHz == frequency }
    }
}

struct ModePreferences {
    private static let key = "display.protectedModes"
    let defaults: UserDefaults

    private var records: [String: Any] { defaults.dictionary(forKey: Self.key) ?? [:] }

    var enabled: Bool { records.keys.contains { self[$0].enabled } }

    subscript(uuid: String) -> ModeProtection {
        get {
            guard let data = records[uuid] as? Data,
                  let rule = try? JSONDecoder().decode(ModeProtection.self, from: data) else { return .init() }
            return rule
        }
        nonmutating set {
            var entries = records
            if newValue.enabled {
                guard let data = try? JSONEncoder().encode(newValue) else { return }
                entries[uuid] = data
            } else {
                entries.removeValue(forKey: uuid)
            }
            if entries.isEmpty { clear() }
            else { defaults.set(entries, forKey: Self.key) }
        }
    }

    func accept(_ mode: DisplayMode, for uuid: String) {
        let saved = self[uuid]
        guard saved.enabled else { return }
        self[uuid] = saved.updating(mode)
    }

    func clear() { defaults.removeObject(forKey: Self.key) }
}
