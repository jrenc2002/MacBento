/**
 * [INPUT]: 鼠标按下时的焦点窗口、指针和屏幕工作区。拖动与松手时再次提供窗口位置和指针。
 * [OUTPUT]: WindowSnap 按指针所在屏幕划分四边与四角。窗口跟随指针移动后才给出候选框。松手必须命中同一框。
 * [POS]: 拖动分屏的几何层。全程使用辅助功能坐标。WindowTile 负责取整和间距。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics

struct WindowSnap {
    struct Desktop: Equatable {
        let id: CGDirectDisplayID
        let frame: CGRect
        let visible: CGRect
    }

    struct Target: Equatable {
        let id: CGDirectDisplayID
        let tile: WindowTile
        let rect: CGRect
    }

    let original: CGRect
    let start: CGPoint
    let desktops: [Desktop]
    let gap: CGFloat

    init?(window: CGRect, pointer: CGPoint, desktops: [Desktop], gap: CGFloat) {
        guard WindowTile.isUsable(window), window.contains(pointer), gap.isFinite,
              desktops.filter({ $0.frame.contains(pointer) }).count == 1,
              Set(desktops.map(\.id)).count == desktops.count, desktops.allSatisfy({
                  WindowTile.isUsable($0.frame) && WindowTile.isUsable($0.visible) && $0.frame.contains($0.visible)
              }) else { return nil }
        original = window
        start = pointer
        self.desktops = desktops
        self.gap = gap
    }

    // MARK: - 可用区域内侧提前 24 点触发。可在碰到系统平铺边界前松手。
    func target(at pointer: CGPoint) -> Target? {
        let matches = desktops.filter { $0.frame.contains(pointer) }
        guard matches.count == 1, let screen = matches.first else { return nil }
        let area = screen.visible
        let dx = min(pointer.x - area.minX, area.maxX - pointer.x)
        let dy = min(pointer.y - area.minY, area.maxY - pointer.y)
        let edge = min(24, min(area.width, area.height) / 8)
        let corner = min(64, min(area.width, area.height) / 4)
        guard min(dx, dy) <= edge else { return nil }
        let left = pointer.x < area.midX
        let top = pointer.y < area.midY
        let tile: WindowTile
        if max(dx, dy) <= corner {
            if top { tile = left ? .tileTopLeft : .tileTopRight }
            else { tile = left ? .tileBottomLeft : .tileBottomRight }
        } else if dx < dy {
            tile = left ? .tileLeft : .tileRight
        } else {
            tile = top ? .tileTop : .tileBottom
        }
        guard let rect = tile.region(in: area, window: original, gap: gap) else { return nil }
        return Target(id: screen.id, tile: tile, rect: rect)
    }

    // 应用可将标题栏限制在菜单栏下方。其他方向仅允许小幅事件时差和取整误差。
    func followsPointer(_ frame: CGRect, at point: CGPoint) -> Bool {
        guard frame.size == original.size, WindowTile.isUsable(frame),
              max(abs(frame.minX - original.minX), abs(frame.minY - original.minY)) >= 8,
              max(abs(point.x - start.x), abs(point.y - start.y)) >= 8 else { return false }
        let expected = original.offsetBy(dx: point.x - start.x, dy: point.y - start.y)
        guard abs(frame.minX - expected.minX) <= 8 else { return false }
        if abs(frame.minY - expected.minY) <= 8 { return true }
        return desktops.contains {
            $0.frame.contains(point) && expected.minY < $0.visible.minY &&
                abs(frame.minY - $0.visible.minY) <= 1
        }
    }

    func released(at point: CGPoint, preview: Target?, frame: CGRect, desktops: [Desktop], gap: CGFloat) -> Target? {
        guard self.desktops == desktops, self.gap == gap, let preview, target(at: point) == preview,
              followsPointer(frame, at: point) else { return nil }
        return preview
    }
}
