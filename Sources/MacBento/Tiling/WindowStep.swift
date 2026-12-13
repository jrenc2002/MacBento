/**
 * [INPUT]: 当前窗口与内存步长。WindowTile 按最大交叠选屏，Area 扣除窗口间距。
 * [OUTPUT]: WindowStep 计算同屏微移、贴边和缩放的目标。移动不收缩窗口，缩放按轴保留已贴住的单边。
 * [POS]: 单窗分屏的纯几何层。WindowStepPicker 选择动作，WindowTiler 核对原位后写入。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics

enum WindowStep {
    enum Distance: Int, CaseIterable {
        case fine = 8, normal = 32, coarse = 64
    }

    case shrink, grow
    case left, right, up, down
    case alignLeft, alignRight, alignTop, alignBottom

    var title: String {
        switch self {
        case .shrink: "缩小"
        case .grow: "放大"
        case .left: "左移"
        case .right: "右移"
        case .up: "上移"
        case .down: "下移"
        case .alignLeft: "贴左"
        case .alignRight: "贴右"
        case .alignTop: "贴顶"
        case .alignBottom: "贴底"
        }
    }

    func target(for window: CGRect, screens: [CGRect], gap: CGFloat, distance: Distance) -> CGRect? {
        guard let index = WindowTile.containing(window, in: screens),
              let box = WindowTile.Area(screens[index], gap: gap)?.box else { return nil }
        // 移动不能暗改尺寸。超出可用区域时，只有明确缩小才允许收进边界。
        guard self == .shrink || (window.width <= box.width && window.height <= box.height) else { return nil }
        let delta = CGFloat(distance.rawValue)
        var rect = window
        switch self {
        case .left: rect.origin.x -= delta
        case .right: rect.origin.x += delta
        case .up: rect.origin.y -= delta
        case .down: rect.origin.y += delta
        case .alignLeft: rect.origin.x = box.minX
        case .alignRight: rect.origin.x = box.maxX - window.width
        case .alignTop: rect.origin.y = box.minY
        case .alignBottom: rect.origin.y = box.maxY - window.height
        case .shrink, .grow:
            let change = self == .grow ? delta : -delta
            rect.size.width = min(window.width + change, box.width)
            rect.size.height = min(window.height + change, box.height)
            guard WindowTile.isUsable(rect) else { return nil }

            // 与辅助功能的回读容差一致。两侧都贴边或都悬空时，保持这一轴的中心。
            func shift(_ leading: CGFloat, _ trailing: CGFloat, _ difference: CGFloat) -> CGFloat {
                switch (abs(leading) <= 1, abs(trailing) <= 1) {
                case (true, false): 0
                case (false, true): difference
                default: (difference / 2).rounded()
                }
            }
            rect.origin.x += shift(window.minX - box.minX, box.maxX - window.maxX, window.width - rect.width)
            rect.origin.y += shift(window.minY - box.minY, box.maxY - window.maxY, window.height - rect.height)
        }
        rect.origin.x = min(max(rect.minX, box.minX), box.maxX - rect.width)
        rect.origin.y = min(max(rect.minY, box.minY), box.maxY - rect.height)
        return rect
    }
}
