/**
 * [INPUT]: 面板提供本地拖动坐标，预设提供相对行列。WindowTile 提供选屏与间距算法。
 * [OUTPUT]: WindowGrid 校验半开区间并描述选区。普通分屏按窗口选屏，拖动分屏直接传入指针所在屏的可用区域。
 * [POS]: 网格手势与窗口写入共用分割线和间距。选区不持有屏幕或窗口句柄。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics

struct WindowGrid: Equatable {
    static let limits = 2...12
    let columns, rows: Int
    let across, down: Range<Int>

    var summary: String {
        func label(_ range: Range<Int>) -> String {
            range.count == 1 ? "\(range.lowerBound + 1)" : "\(range.lowerBound + 1)–\(range.upperBound)"
        }
        return "第 \(label(across)) 列 · 第 \(label(down)) 行"
    }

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
        guard let index = WindowTile.containing(window, in: screens) else { return nil }
        return region(in: screens[index], gap: gap)
    }

    func region(in visible: CGRect, gap: CGFloat) -> CGRect? {
        guard let area = WindowTile.Area(visible, gap: gap) else { return nil }
        return area.cell(across.lowerBound, down.lowerBound, columns, rows,
                         span: across.count, depth: down.count)
    }
}

// MARK: - 预设仅存行列边界。先验证顺序，再构造区间，避免损坏的存档触发越界。
extension WindowGrid: Codable {
    private struct Cells: Codable {
        let columns, rows, left, top, right, bottom: Int
    }

    init(from decoder: Decoder) throws {
        let cells = try Cells(from: decoder)
        guard Self.limits.contains(cells.columns), Self.limits.contains(cells.rows),
              0 <= cells.left, cells.left < cells.right, cells.right <= cells.columns,
              0 <= cells.top, cells.top < cells.bottom, cells.bottom <= cells.rows else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "网格选区越界。"))
        }
        columns = cells.columns
        rows = cells.rows
        across = cells.left..<cells.right
        down = cells.top..<cells.bottom
    }

    func encode(to encoder: Encoder) throws {
        try Cells(columns: columns, rows: rows, left: across.lowerBound, top: down.lowerBound,
                  right: across.upperBound, bottom: down.upperBound).encode(to: encoder)
    }
}
