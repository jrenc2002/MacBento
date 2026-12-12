/**
 * [INPUT]: 屏幕可用区域、当前窗口和间距。坐标以主屏左上角为原点，向下为正。
 * [OUTPUT]: WindowTile.Area 为预设与网格选区提供相同的分割线与间距。不可用的目标返回 nil。
 * [POS]: 分屏的纯几何层。不读取窗口、权限或显示器状态。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics

enum WindowTile: String, CaseIterable {
    case tileLeft, tileRight, tileTop, tileBottom
    case tileTopLeft, tileTopRight, tileBottomLeft, tileBottomRight
    case tileFirst, tileMiddle, tileLast, tileFirstTwo, tileLastTwo
    case tileMaximize, tileCenter, tilePrevious, tileNext, tileRestore

    static let groups: [(title: String, tiles: [Self])] = [
        ("对半分", [.tileLeft, .tileRight, .tileTop, .tileBottom]),
        ("四角", [.tileTopLeft, .tileTopRight, .tileBottomLeft, .tileBottomRight]),
        ("三等分", [.tileFirst, .tileMiddle, .tileLast, .tileFirstTwo, .tileLastTwo]),
        ("窗口与屏幕", [.tileMaximize, .tileCenter, .tilePrevious, .tileNext, .tileRestore])
    ]

    var title: String {
        switch self {
        case .tileLeft: "左半屏"
        case .tileRight: "右半屏"
        case .tileTop: "上半屏"
        case .tileBottom: "下半屏"
        case .tileTopLeft: "左上角"
        case .tileTopRight: "右上角"
        case .tileBottomLeft: "左下角"
        case .tileBottomRight: "右下角"
        case .tileFirst: "左 1/3"
        case .tileMiddle: "中 1/3"
        case .tileLast: "右 1/3"
        case .tileFirstTwo: "左 2/3"
        case .tileLastTwo: "右 2/3"
        case .tileMaximize: "铺满"
        case .tileCenter: "居中"
        case .tilePrevious: "上一屏"
        case .tileNext: "下一屏"
        case .tileRestore: "还原窗口"
        }
    }

    var crossesScreens: Bool { self == .tilePrevious || self == .tileNext }

    // MARK: - AppKit 和辅助功能共用逻辑点。所有屏幕都绕同一条主屏顶边翻转。
    static func topDown(_ rect: CGRect, primaryTop: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryTop - rect.maxY, width: rect.width, height: rect.height)
    }

    static func isUsable(_ rect: CGRect) -> Bool {
        !rect.isNull && !rect.isInfinite && rect.size.width >= 1 && rect.size.height >= 1 &&
            rect.minX.isFinite && rect.minY.isFinite && rect.maxX.isFinite && rect.maxY.isFinite
    }

    static func containing(_ window: CGRect, in screens: [CGRect]) -> Int? {
        guard isUsable(window) else { return nil }
        var best: Int?, largest: CGFloat = 0
        for (index, screen) in screens.enumerated() where isUsable(screen) {
            let overlap = window.intersection(screen)
            guard !overlap.isNull else { continue }
            let area = overlap.width * overlap.height
            if area > largest { best = index; largest = area }
        }
        return best
    }

    func target(for window: CGRect, screens: [CGRect], gap: CGFloat) -> CGRect? {
        guard let index = Self.containing(window, in: screens), gap.isFinite else { return nil }
        let area = screens[index]
        if crossesScreens {
            guard screens.count > 1 else { return nil }
            let offset = self == .tileNext ? 1 : -1
            let destination = screens[(index + offset + screens.count) % screens.count]
            guard Self.isUsable(destination) else { return nil }
            // 两侧边界按相同方式取整。相邻的两个窗口移到新屏幕后仍然相邻。
            func scaled(_ value: CGFloat, _ start: CGFloat, _ length: CGFloat, _ newLength: CGFloat) -> CGFloat {
                (min(1, max(0, (value - start) / length)) * newLength).rounded()
            }
            let left = scaled(window.minX, area.minX, area.width, destination.width)
            let right = scaled(window.maxX, area.minX, area.width, destination.width)
            let top = scaled(window.minY, area.minY, area.height, destination.height)
            let bottom = scaled(window.maxY, area.minY, area.height, destination.height)
            let result = CGRect(x: destination.minX + left, y: destination.minY + top,
                                width: right - left, height: bottom - top)
            return Self.isUsable(result) ? result : nil
        }
        return region(in: area, window: window, gap: gap)
    }

    // MARK: - 共享分割线。余数分给相邻格，间距同时用于边缘和窗口之间。
    struct Area {
        let box: CGRect
        private let inset: CGFloat

        init?(_ area: CGRect, gap: CGFloat) {
            guard WindowTile.isUsable(area), gap.isFinite else { return nil }
            inset = max(0, min(32, gap.rounded()))
            box = area.insetBy(dx: inset, dy: inset)
            guard WindowTile.isUsable(box) else { return nil }
        }

        func cell(_ x: Int, _ y: Int, _ columns: Int, _ rows: Int, span: Int = 1, depth: Int = 1) -> CGRect? {
            func cut(_ index: Int, _ count: Int, _ length: CGFloat) -> CGFloat {
                ((length + inset) * CGFloat(index) / CGFloat(count)).rounded(.down)
            }
            let left = cut(x, columns, box.width), top = cut(y, rows, box.height)
            let right = cut(x + span, columns, box.width) - inset
            let bottom = cut(y + depth, rows, box.height) - inset
            guard right - left >= 1, bottom - top >= 1 else { return nil }
            return CGRect(x: box.minX + left, y: box.minY + top, width: right - left, height: bottom - top)
        }
    }

    func region(in area: CGRect, window: CGRect, gap: CGFloat) -> CGRect? {
        guard let grid = Area(area, gap: gap) else { return nil }
        switch self {
        case .tileLeft: return grid.cell(0, 0, 2, 1)
        case .tileRight: return grid.cell(1, 0, 2, 1)
        case .tileTop: return grid.cell(0, 0, 1, 2)
        case .tileBottom: return grid.cell(0, 1, 1, 2)
        case .tileTopLeft: return grid.cell(0, 0, 2, 2)
        case .tileTopRight: return grid.cell(1, 0, 2, 2)
        case .tileBottomLeft: return grid.cell(0, 1, 2, 2)
        case .tileBottomRight: return grid.cell(1, 1, 2, 2)
        case .tileFirst: return grid.cell(0, 0, 3, 1)
        case .tileMiddle: return grid.cell(1, 0, 3, 1)
        case .tileLast: return grid.cell(2, 0, 3, 1)
        case .tileFirstTwo: return grid.cell(0, 0, 3, 1, span: 2)
        case .tileLastTwo: return grid.cell(1, 0, 3, 1, span: 2)
        case .tileMaximize: return grid.box
        case .tileCenter:
            guard Self.isUsable(window) else { return nil }
            let box = grid.box
            let w = min(box.width, window.width), h = min(box.height, window.height)
            return CGRect(x: box.minX + floor((box.width - w) / 2), y: box.minY + floor((box.height - h) / 2),
                          width: w, height: h)
        case .tilePrevious, .tileNext, .tileRestore: return nil
        }
    }
}
