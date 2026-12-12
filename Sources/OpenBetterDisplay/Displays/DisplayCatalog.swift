/**
 * [INPUT]: 读取 AppKit 当前桌面与 CoreGraphics 公开的完整模式列表。
 * [OUTPUT]: DisplayInfo 提供连接快照，DisplayCatalog 负责按设备身份重新定位模式。
 * [POS]: 隔离易变的显示编号。收藏用系统 UUID 保存，切换前再次核对身份。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit

struct DisplayInfo: Identifiable, Codable {
    let id: CGDirectDisplayID
    let uuid, name: String
    let builtIn, primary: Bool
    let current: DisplayMode
    let modes: [DisplayMode]
    var choices: [DisplayMode] { DisplayMode.choices(modes, near: current) }
    var rates: [DisplayMode] {
        modes.filter { $0.sameScale(as: current) }.sorted { $0.milliHz > $1.milliHz }
    }
    var symbol: String { builtIn ? "laptopcomputer" : "display" }
    var favoriteKey: String { "favorites." + uuid }
}

enum DisplayCatalog {
    static func identity(_ id: CGDirectDisplayID) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }

    static func available(_ id: CGDirectDisplayID) -> [CGDisplayMode] {
        let options = [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary
        return (CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode] ?? [])
            .filter { $0.isUsableForDesktopGUI() }
    }

    @MainActor static func screens() -> [DisplayInfo] {
        NSScreen.screens.compactMap { screen in
            guard let id = screen.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID,
                  let uuid = identity(id), let native = CGDisplayCopyDisplayMode(id) else { return nil }
            let current = DisplayMode(native)
            let modes = Set(available(id).map(DisplayMode.init) + [current]).sorted { $0.id < $1.id }
            return DisplayInfo(id: id, uuid: uuid, name: screen.localizedName,
                               builtIn: CGDisplayIsBuiltin(id) != 0, primary: id == CGMainDisplayID(),
                               current: current, modes: modes)
        }
    }
}
