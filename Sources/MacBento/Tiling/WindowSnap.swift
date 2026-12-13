/**
 * [INPUT]: 鼠标按下时的焦点窗口、指针、桌面与 WindowSnapBinding。松手时复核桌面、间距和绑定。
 * [OUTPUT]: WindowSnap 先命中四边与四角，再选择内置布局、网格预设或关闭。跨屏时按指针所在屏换算。
 * [POS]: 拖动分屏的几何层。预览与松手共用同一目标和名称。关闭角落时不回退到相邻边缘。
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
        let title: String
    }

    let original: CGRect
    let start: CGPoint
    let desktops: [Desktop]
    let gap: CGFloat
    let bindings: WindowSnapBinding.Map

    init?(window: CGRect, pointer: CGPoint, desktops: [Desktop], gap: CGFloat,
          bindings: WindowSnapBinding.Map = [:]) {
        guard WindowTile.isUsable(window), window.contains(pointer), gap.isFinite,
              desktops.filter({ $0.frame.contains(pointer) }).count == 1,
              Set(desktops.map(\.id)).count == desktops.count, desktops.allSatisfy({
                  WindowTile.isUsable($0.frame) && WindowTile.isUsable($0.visible) && $0.frame.contains($0.visible)
              }) else { return nil }
        original = window
        start = pointer
        self.desktops = desktops
        self.gap = gap
        self.bindings = bindings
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
        switch bindings[tile] {
        case .disabled:
            return nil
        case .preset(let saved):
            guard let rect = saved.grid.region(in: area, gap: gap) else { return nil }
            return Target(id: screen.id, tile: tile, rect: rect, title: saved.name)
        case nil:
            guard let rect = tile.region(in: area, window: original, gap: gap) else { return nil }
            return Target(id: screen.id, tile: tile, rect: rect, title: tile.title)
        }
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

    func released(at point: CGPoint, preview: Target?, frame: CGRect, desktops: [Desktop], gap: CGFloat,
                  bindings: WindowSnapBinding.Map = [:]) -> Target? {
        guard self.desktops == desktops, self.gap == gap, self.bindings == bindings,
              let preview, target(at: point) == preview,
              followsPointer(frame, at: point) else { return nil }
        return preview
    }
}
