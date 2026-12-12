/**
 * [INPUT]: WindowTile 给出同一屏幕的分割位置。WindowTiler 提供两扇窗口、身份复核、屏幕与历史。
 * [OUTPUT]: WindowPairAction 用快捷键编号声明四种排列、交换与成对还原。WindowPair 在写入前核对两窗，失败时撤回第一窗。
 * [POS]: 分屏的双窗操作。使用 WindowPlacement 的写入和回读规则，两窗都成功后才一起更新历史。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct WindowPairFrames: Equatable {
    let first: CGRect
    let second: CGRect
}

enum WindowPairAction: String, CaseIterable {
    case sideBySide = "pairSideBySide"
    case stacked = "pairStacked"
    case wideLeft = "pairWideLeft"
    case wideRight = "pairWideRight"
    case swap = "pairSwap"
    case restore = "pairRestore"

    static let hint = "请依次切换到两个不同的应用，再回这里分屏。"

    var title: String {
        switch self {
        case .sideBySide: "左右"
        case .stacked: "上下"
        case .wideLeft: "左大"
        case .wideRight: "右大"
        case .swap: "交换位置"
        case .restore: "还原两窗"
        }
    }

    // 面板预览和实际落点使用同一对分割线。交换与还原取自已有窗口，不使用比例。
    func regions(in area: CGRect, gap: CGFloat) -> WindowPairFrames? {
        let tiles: (WindowTile, WindowTile)
        switch self {
        case .sideBySide: tiles = (.tileLeft, .tileRight)
        case .stacked: tiles = (.tileTop, .tileBottom)
        case .wideLeft: tiles = (.tileFirstTwo, .tileLast)
        case .wideRight: tiles = (.tileFirst, .tileLastTwo)
        case .swap, .restore: return nil
        }
        guard let a = tiles.0.region(in: area, window: area, gap: gap),
              let b = tiles.1.region(in: area, window: area, gap: gap) else { return nil }
        return WindowPairFrames(first: a, second: b)
    }
}

enum WindowPairError: String, LocalizedError {
    case changed = "应用、焦点窗口或屏幕已变化，请重新选择。"
    case outside = "找不到两扇窗口所在的屏幕，请检查屏幕连接。"
    case invalid = "分屏区域不足，请减小窗口间距。"
    case missing = "两扇窗口没有匹配的分屏记录，或已单独移动。"
    case disconnected = "原屏幕已断开，无法还原两窗。"
    case rollback = "双窗分屏失败，无法确认第一扇窗口已还原。"

    var errorDescription: String? { rawValue }
}

@MainActor
struct WindowPair<Handle> {
    let first: Handle
    let second: Handle
    let placement: (Handle) -> WindowPlacement
    let isCurrent: () throws -> Bool

    func apply(_ action: WindowPairAction, screens: [CGRect], gap: CGFloat,
               history: inout WindowHistory<Handle>) throws {
        guard !history.matches(first, second) else { throw WindowPairError.changed }
        let a = placement(first), b = placement(second)
        let start = try WindowPairFrames(first: a.read(), second: b.read())
        guard let index = WindowTile.containing(start.first, in: screens),
              WindowTile.containing(start.second, in: screens) != nil else { throw WindowPairError.outside }
        let target: WindowPairFrames
        switch action {
        case .restore:
            guard let saved = history.pairOriginals(first, second, at: start) else { throw WindowPairError.missing }
            guard WindowTile.containing(saved.first, in: screens) != nil,
                  WindowTile.containing(saved.second, in: screens) != nil else { throw WindowPairError.disconnected }
            target = saved
        case .swap:
            target = WindowPairFrames(first: start.second, second: start.first)
        default:
            guard let frames = action.regions(in: screens[index], gap: gap) else { throw WindowPairError.invalid }
            target = frames
        }

        let placeFirst = try a.prepare(target.first, from: start.first)
        let placeSecond = try b.prepare(target.second, from: start.second)
        guard try isCurrent() else { throw WindowPairError.changed }
        let placedFirst = try placeFirst()
        let placedSecond: CGRect
        do {
            guard try isCurrent() else { throw WindowPairError.changed }
            placedSecond = try placeSecond()
        } catch {
            // 第二窗由自己的写入路径撤回。仅在第一窗仍处于本次落点时撤回它。
            if placedFirst != start.first {
                do { _ = try a.prepare(start.first, from: placedFirst)() }
                catch { throw WindowPairError.rollback }
            }
            throw error
        }

        if action == .restore {
            history.remove(first)
            history.remove(second)
        } else {
            let result = WindowPairFrames(first: placedFirst, second: placedSecond)
            history.recordPair(first, second, from: start, to: result)
        }
    }
}
