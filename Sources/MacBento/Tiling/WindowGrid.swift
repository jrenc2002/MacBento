/**
 * [INPUT]: 面板提供网格行列和本地拖动坐标。WindowTile 提供选屏与间距算法。
 * [OUTPUT]: WindowGrid 用半开区间保留选中行列。执行时按目标窗口所在屏幕换算矩形。
 * [POS]: 网格手势与窗口写入之间的纯几何层。选区不持有屏幕或窗口句柄。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics

struct WindowGrid: Equatable {
    static let limits = 2...12
    let columns, rows: Int
    let across, down: Range<Int>

    // MARK: - 起点必须在面板内。松手越界时选到最近的外边缘。
    init?(columns: Int, rows: Int, from start: CGPoint, to end: CGPoint, in size: CGSize) {
        guard Self.limits.contains(columns), Self.limits.contains(rows),
              WindowTile.isUsable(CGRect(origin: .zero, size: size)),
              start.x.isFinite, start.y.isFinite, end.x.isFinite, end.y.isFinite,
              (0...size.width).contains(start.x), (0...size.height).contains(start.y) else { return nil }
        func range(_ a: CGFloat, _ b: CGFloat, _ length: CGFloat, _ count: Int) -> Range<Int> {
            func index(_ value: CGFloat) -> Int {
                let fraction = min(length, max(0, value)) / length
                return min(count - 1, Int(fraction * CGFloat(count)))
            }
            let first = index(a), last = index(b)
            return min(first, last)..<(max(first, last) + 1)
        }
        self.columns = columns
        self.rows = rows
        across = range(start.x, end.x, size.width, columns)
        down = range(start.y, end.y, size.height, rows)
    }

    func target(for window: CGRect, screens: [CGRect], gap: CGFloat) -> CGRect? {
        guard let index = WindowTile.containing(window, in: screens),
              let area = WindowTile.Area(screens[index], gap: gap) else { return nil }
        return area.cell(across.lowerBound, down.lowerBound, columns, rows,
                         span: across.count, depth: down.count)
    }
}
