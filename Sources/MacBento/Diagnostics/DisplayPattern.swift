/**
 * [INPUT]: Core Graphics 接收绘图区和背板倍率。键盘事件提供物理键码和长按标志。
 * [OUTPUT]: DisplayPattern 绘制九种检测图。手动左右切换，长按不重复。
 * [POS]: Diagnostics 的纯绘制层。小样和全屏共用同一条路径，不缓存大图，不接触显示器设置。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics

enum DisplayPattern: Int, CaseIterable {
    case grid, black, white, red, green, blue, gray, steps, gradient

    var title: String {
        switch self {
        case .grid: "网格"
        case .black: "黑色"
        case .white: "白色"
        case .red: "红色"
        case .green: "绿色"
        case .blue: "蓝色"
        case .gray: "中灰"
        case .steps: "灰阶"
        case .gradient: "渐变"
        }
    }

    var hint: String {
        switch self {
        case .grid: "检查直线是否连续，圆形是否变形。"
        case .black: "观察亮点和边缘漏光。"
        case .white: "观察暗点、污斑和局部偏色。"
        case .red, .green, .blue: "查看纯色中是否出现异色点或暗点。"
        case .gray: "比较中央和四角的亮度与色调。"
        case .steps: "查看由暗到亮的 16 级灰阶能否分辨。"
        case .gradient: "观察过渡是否平滑，有无条带或偏色。"
        }
    }

    // MARK: - 只接受单次按键。按住方向键不会连续翻过明暗画面。
    enum Action: Equatable { case show(DisplayPattern), exit, none }

    func action(key: UInt16, repeating: Bool) -> Action {
        if key == 53 { return .exit }
        guard !repeating, key == 123 || key == 124 else { return .none }
        let count = Self.allCases.count
        return .show(Self.allCases[(rawValue + (key == 123 ? count - 1 : 1)) % count])
    }

    // MARK: - 全部填满绘图区。色阶边界与网格线均对齐渲染像素。
    func draw(in context: CGContext, bounds: CGRect, scale: CGFloat) {
        guard !bounds.isEmpty, !bounds.isInfinite, scale.isFinite, scale > 0 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: bounds)
        func fill(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) {
            context.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: 1))
            context.fill(bounds)
        }
        switch self {
        case .black: fill(0, 0, 0)
        case .white: fill(1, 1, 1)
        case .red: fill(1, 0, 0)
        case .green: fill(0, 1, 0)
        case .blue: fill(0, 0, 1)
        case .gray: fill(0.5, 0.5, 0.5)
        case .steps:
            context.setShouldAntialias(false)
            for i in 0..<16 {
                let v = CGFloat(i) / 15
                let x = bounds.minX + bounds.width * CGFloat(i) / 16
                context.setFillColor(CGColor(srgbRed: v, green: v, blue: v, alpha: 1))
                context.fill(CGRect(x: x, y: bounds.minY, width: bounds.width / 16, height: bounds.height))
            }
        case .gradient:
            guard let rgb = CGColorSpace(name: CGColorSpace.sRGB),
                  let ramp = CGGradient(colorSpace: rgb, colorComponents: [0, 0, 0, 1, 1, 1, 1, 1],
                                        locations: nil, count: 2) else { return }
            context.drawLinearGradient(ramp, start: bounds.origin,
                                       end: CGPoint(x: bounds.maxX, y: bounds.minY), options: [])
        case .grid:
            fill(0.09, 0.09, 0.09)
            let side = min(bounds.width, bounds.height)
            let step = max(1, (side * scale / 9).rounded()) / scale
            let pixel = 1 / scale
            func origin(_ mid: CGFloat, _ length: CGFloat) -> CGFloat {
                (mid * scale).rounded(.down) / scale + pixel / 2 - (length / (2 * step)).rounded(.up) * step
            }
            context.setStrokeColor(CGColor(gray: 0.62, alpha: 1))
            context.setLineWidth(pixel)
            for x in stride(from: origin(bounds.midX, bounds.width), to: bounds.maxX, by: step) {
                context.move(to: CGPoint(x: x, y: bounds.minY))
                context.addLine(to: CGPoint(x: x, y: bounds.maxY))
            }
            for y in stride(from: origin(bounds.midY, bounds.height), to: bounds.maxY, by: step) {
                context.move(to: CGPoint(x: bounds.minX, y: y))
                context.addLine(to: CGPoint(x: bounds.maxX, y: y))
            }
            context.strokePath()
            context.setStrokeColor(CGColor(gray: 1, alpha: 1))
            context.setLineWidth(2 * pixel)
            let radius = side * 0.4
            context.strokeEllipse(in: CGRect(x: bounds.midX - radius, y: bounds.midY - radius,
                                             width: 2 * radius, height: 2 * radius))
            context.stroke(bounds.insetBy(dx: pixel, dy: pixel))
        }
    }
}
