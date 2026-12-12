/**
 * [INPUT]: 使用原始帧范围、播放区域和相对选区
 * [OUTPUT]: StreamCrop 校验相对选区并换算像素范围，StreamAnchor 用稳定的预设标识对齐画面或浮窗
 * [POS]: 播放与裁剪编辑器共享坐标约定，缩放和屏幕变化不改写选区
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics

struct StreamCrop: Equatable, Codable {
    var x: CGFloat = 0
    var y: CGFloat = 0
    var width: CGFloat = 1
    var height: CGFloat = 1

    var isValid: Bool {
        (0...0.99).contains(x) && (0...0.99).contains(y)
            && (0.01...1).contains(width) && (0.01...1).contains(height)
            && x + width <= 1 && y + height <= 1
    }

    static func drag(from start: CGPoint, to end: CGPoint, in size: CGSize) -> Self {
        let left = min(0.99, max(0, min(start.x, end.x) / size.width))
        let top = min(0.99, max(0, min(start.y, end.y) / size.height))
        let right = min(1, max(start.x, end.x) / size.width)
        let bottom = min(1, max(start.y, end.y) / size.height)
        return Self(x: left, y: top, width: max(0.01, right - left), height: max(0.01, bottom - top))
    }

    func pixels(in frame: CGRect) -> CGRect {
        // Core Image 的原点在左下，选区原点在左上。先约束边界，保留至少一个像素。
        let left = max(frame.minX, min(frame.maxX - 1, frame.minX + (x * frame.width).rounded()))
        let top = min(frame.maxY, max(frame.minY + 1, frame.maxY - (y * frame.height).rounded()))
        let w = min(frame.maxX - left, max(1, (width * frame.width).rounded()))
        let h = min(top - frame.minY, max(1, (height * frame.height).rounded()))
        return CGRect(x: left, y: top - h, width: w, height: h)
    }
}

enum StreamAnchor: String, CaseIterable, Codable {
    case topLeft, top, topRight, left, center, right, bottomLeft, bottom, bottomRight

    var title: String {
        switch self {
        case .topLeft: "左上"
        case .top: "顶部"
        case .topRight: "右上"
        case .left: "左侧"
        case .center: "居中"
        case .right: "右侧"
        case .bottomLeft: "左下"
        case .bottom: "底部"
        case .bottomRight: "右下"
        }
    }

    func origin(of size: CGSize, in bounds: CGRect) -> CGPoint {
        let x: CGFloat
        let y: CGFloat
        switch self {
        case .topLeft, .left, .bottomLeft: x = bounds.minX
        case .topRight, .right, .bottomRight: x = bounds.maxX - size.width
        default: x = bounds.midX - size.width / 2
        }
        switch self {
        case .topLeft, .top, .topRight: y = bounds.maxY - size.height
        case .bottomLeft, .bottom, .bottomRight: y = bounds.minY
        default: y = bounds.midY - size.height / 2
        }
        return CGPoint(x: x, y: y)
    }
}
