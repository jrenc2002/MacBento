/**
 * [INPUT]: DisplayInfo 提供缩放步进、刷新率与完整模式。Workspace 提供指针屏和按 UUID 保存的收藏。
 * [OUTPUT]: ScreenShortcut 根据桌面快照返回待试用的模式、全屏睡眠请求或无法切换的原因。
 * [POS]: 只计算快捷键目标。真实操作留给 Workspace 和已有的试用流程。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics

enum ScreenShortcut {
    case preview(DisplayInfo, DisplayMode)
    case sleep
    case unavailable(String)

    static func resolve(_ action: ShortcutAction, screens: [DisplayInfo],
                        pointer: CGDirectDisplayID?, favorites: [String: Set<String>]) -> Self {
        if action == .sleepDisplays { return .sleep }
        guard let screen = screens.first(where: { $0.id == pointer }) else {
            return .unavailable("指针所在屏幕不可用")
        }
        let current = screen.current
        switch action {
        case .largerText, .moreSpace:
            let steps = screen.scaleSteps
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
