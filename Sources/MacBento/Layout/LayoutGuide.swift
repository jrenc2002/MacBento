/**
 * [INPUT]: LayoutDraft 提供非镜像桌面。拖动手势提供画布位移、网格步长和 Shift 状态。
 * [OUTPUT]: LayoutProjection 换算画布坐标。LayoutPlacement 保存可用落点、相邻桌面和对齐参考线。
 * [POS]: 拖动预览和落点共用同一计算。网格仅改变贴边方向的偏移，不改变系统布局。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation
import CoreGraphics

enum LayoutGrid: Int, CaseIterable {
    case off = 0, fine = 32, regular = 64, coarse = 128
}

struct LayoutProjection {
    let scale: CGFloat
    let zero: CGPoint

    init(desktops: [LayoutScreen], size: CGSize) {
        let area = desktops.reduce(CGRect.null) { $0.union($1.frame) }
        let bounds = area.isNull ? CGRect.zero : area
        scale = max(0.001, min((size.width - 40) / max(1, bounds.width),
                               (size.height - 28) / max(1, bounds.height)))
        zero = CGPoint(x: size.width / 2 - bounds.midX * scale, y: size.height / 2 - bounds.midY * scale)
    }

    func canvas(_ rect: CGRect) -> CGRect {
        CGRect(x: zero.x + rect.minX * scale, y: zero.y + rect.minY * scale,
               width: rect.width * scale, height: rect.height * scale)
    }

    func target(_ screen: LayoutScreen, delta: CGSize) -> CGPoint {
        CGPoint(x: screen.frame.minX + delta.width / scale, y: screen.frame.minY + delta.height / scale)
    }
}

struct LayoutPlacement: Equatable {
    let frame: CGRect
    let peer: CGRect
    let sideBySide: Bool

    // 接缝给出贴边方向。奇数尺寸允许中心线相差半个桌面点。
    var vertical: CGFloat? {
        if sideBySide { return frame.minX == peer.maxX ? frame.minX : frame.maxX }
        return aligned(frame.minX, frame.width, peer.minX, peer.width)
    }

    var horizontal: CGFloat? {
        if !sideBySide { return frame.minY == peer.maxY ? frame.minY : frame.maxY }
        return aligned(frame.minY, frame.height, peer.minY, peer.height)
    }

    private func aligned(_ start: CGFloat, _ length: CGFloat, _ other: CGFloat, _ size: CGFloat) -> CGFloat? {
        let middle = other + size / 2
        if abs(start + length / 2 - middle) <= 0.5 { return middle }
        if start == other { return other }
        if start + length == other + size { return other + size }
        return nil
    }
}

extension LayoutDraft {
    // ---- 屏幕始终共享一段边。Shift 只跳过对齐和网格，不允许重叠。 ----
    func placement(_ id: CGDirectDisplayID, to point: CGPoint, tolerance: CGFloat,
                   grid: LayoutGrid = .off) -> LayoutPlacement? {
        guard let screen = desktops.first(where: { $0.id == id }),
              point.x.isFinite, point.y.isFinite else { return nil }
        let size = screen.frame.size
        let peers = desktops.filter { $0.id != id }.map(\.frame)
        var best: LayoutPlacement?
        var nearest = CGFloat.infinity
        for peer in peers {
            func consider(_ x: CGFloat, _ y: CGFloat, sideBySide: Bool) {
                let distance = hypot(x - point.x, y - point.y)
                guard distance < nearest else { return }
                let candidate = CGRect(origin: CGPoint(x: x, y: y), size: size)
                guard !peers.contains(where: { !$0.intersection(candidate).isEmpty }) else { return }
                best = LayoutPlacement(frame: candidate, peer: peer, sideBySide: sideBySide)
                nearest = distance
            }
            let x = Self.align(point.x, size.width, peer.minX, peer.maxX, tolerance, grid)
            let y = Self.align(point.y, size.height, peer.minY, peer.maxY, tolerance, grid)
            consider(x, peer.minY - size.height, sideBySide: false)
            consider(x, peer.maxY, sideBySide: false)
            consider(peer.minX - size.width, y, sideBySide: true)
            consider(peer.maxX, y, sideBySide: true)
        }
        return best
    }

    private static func align(_ value: CGFloat, _ length: CGFloat, _ start: CGFloat, _ end: CGFloat,
                              _ tolerance: CGFloat, _ grid: LayoutGrid) -> CGFloat {
        let anchors = [start, (start + end - length) / 2, end - length]
        if let best = anchors.min(by: { abs($0 - value) < abs($1 - value) }), abs(best - value) <= tolerance {
            return best.rounded()
        }
        let step = CGFloat(grid.rawValue)
        let snapped = step > 0 ? (value / step).rounded() * step : value
        let overlap = min(48, length / 2, (end - start) / 2)
        return min(end - overlap, max(start + overlap - length, snapped)).rounded()
    }
}
