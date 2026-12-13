/**
 * [INPUT]: DisplayInfo 提供缩放步进、刷新率与完整模式。Workspace 提供指针屏、收藏和已保留的模式。ModeSlots 按 UUID 查找编号。ScaleLimits 仅约束缩放步进。
 * [OUTPUT]: ScreenShortcut 与模式浏览器共用系统档位匹配。根据桌面快照返回待试用的模式、全屏睡眠请求或无法切换的原因。
 * [POS]: 只计算快捷键目标。真实操作留给 Workspace 和已有的试用流程。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics
import Foundation

enum ScreenShortcut {
    case preview(DisplayInfo, DisplayMode)
    case sleep
    case unavailable(String)

    static func systemMode(_ action: ShortcutAction, on screen: DisplayInfo) -> DisplayMode? {
        switch action {
        case .defaultMode:
            let basis = screen.scaleReference
            return screen.choices.first {
                $0.width == basis?.defaultWidth && $0.height == basis?.defaultHeight &&
                $0.pixelWidth == basis?.defaultPixelWidth && $0.pixelHeight == basis?.defaultPixelHeight
            }
        case .nativeMode, .nativeHiDPI:
            let basis = screen.scaleReference
            let factor = action == .nativeHiDPI ? 2 : 1
            return screen.choices.first {
                $0.pixelWidth == basis?.nativeWidth && $0.pixelHeight == basis?.nativeHeight &&
                $0.width * factor == $0.pixelWidth && $0.height * factor == $0.pixelHeight
            }
        default: return nil
        }
    }

    static func resolve(_ action: ShortcutAction, screens: [DisplayInfo],
                        pointer: CGDirectDisplayID?, favorites: [String: Set<String>],
                        defaults: UserDefaults = .standard, previous: (DisplayInfo) -> DisplayMode? = { _ in nil }) -> Self {
        if action == .sleepDisplays { return .sleep }
        guard let screen = screens.first(where: { $0.id == pointer }) else {
            return .unavailable("指针所在屏幕不可用")
        }
        let current = screen.current
        func preview(_ mode: DisplayMode?, missing: String) -> Self {
            guard screens.filter({ $0.uuid == screen.uuid }).count == 1 else {
                return .unavailable("无法唯一识别这台显示器")
            }
            guard let mode, screen.modes.contains(mode) else { return .unavailable(missing) }
            guard mode != current else { return .unavailable("已在使用此模式") }
            return .preview(screen, mode)
        }
        if let slot = action.modeSlot {
            let slots = ModeSlots(uuid: screen.uuid, defaults: defaults)
            guard let id = slots[slot], favorites[screen.uuid]?.contains(id) == true else {
                return .unavailable("尚未指定分辨率收藏 \(slot)")
            }
            return preview(screen.modes.first { $0.id == id }, missing: "此收藏模式当前不可用")
        }
        switch action {
        case .lastMode:
            return preview(previous(screen), missing: "没有可切回的显示模式")
        case .defaultMode, .nativeMode, .nativeHiDPI:
            return preview(systemMode(action, on: screen),
                           missing: action == .defaultMode ? "无法确定默认分辨率" : "没有匹配的原生模式")
        case .largerText, .moreSpace:
            let limits = ScaleLimits.load(screen.uuid, from: defaults)
            let steps = limits.filtered(screen.scaleSteps, current: current)
            guard let index = steps.firstIndex(of: current) else { return .unavailable("当前缩放不可用") }
            let next = index + (action == .moreSpace ? 1 : -1)
            guard steps.indices.contains(next) else { return .unavailable("已到缩放边界") }
            return .preview(screen, steps[next])
        case .previousFavorite, .nextFavorite:
            // 按概览菜单顺序循环。当前模式即使未收藏，也能确定相邻的收藏。
            let saved = favorites[screen.uuid] ?? []
            let modes = screen.modes
            guard let index = modes.firstIndex(of: current) else { return .unavailable("当前模式不可用") }
            let indices = modes.indices.filter { $0 != index && saved.contains(modes[$0].id) }
            let next = action == .nextFavorite
                ? indices.first(where: { $0 > index }) ?? indices.first
                : indices.last(where: { $0 < index }) ?? indices.last
            guard let next else { return .unavailable("没有其他可用收藏") }
            return .preview(screen, modes[next])
        case .toggleHiDPI:
            let pairs = screen.choices.filter {
                $0.width == current.width && $0.height == current.height && $0.hiDPI != current.hiDPI
            }
            guard let next = pairs.min(by: { abs($0.milliHz - current.milliHz) < abs($1.milliHz - current.milliHz) })
            else { return .unavailable("当前分辨率无法切换 HiDPI") }
            return .preview(screen, next)
        case .refreshRateUp, .refreshRateDown:
            // 系统将自动刷新率报为零。它不代表最低频率。
            guard current.milliHz > 0 else { return .unavailable("当前刷新率为自动") }
            let rates = screen.rates
            let next = action == .refreshRateUp
                ? rates.last { $0.milliHz > current.milliHz }
                : rates.first { $0.milliHz > 0 && $0.milliHz < current.milliHz }
            guard let next else { return .unavailable("已到刷新率边界") }
            return .preview(screen, next)
        default:
            return .unavailable("此操作不切换显示模式")
        }
    }
}
