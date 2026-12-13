/**
 * [INPUT]: 使用已绑定的整屏请求、绘制选区、画布像素和原屏桌面坐标。
 * [OUTPUT]: StreamPointer 反算点击位置，执行前复核画面与设备。移动回调不发送鼠标事件。
 * [POS]: 会话仅在采集开始时记录原屏。浮窗按需计算位置，指令不持有视频帧。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreImage

extension StreamRoute {
    var supportsPointer: Bool {
        guard case .screen = request.source else { return false }
        return target == nil && !paused
    }
}

struct StreamPointerSource: Equatable {
    let id: CGDirectDisplayID
    let uuid: String
    let bounds: CGRect
    let rotation: Double

    static func current(_ id: CGDirectDisplayID) -> Self? {
        guard DisplayCatalog.isOnline(id), CGDisplayIsActive(id) == 1, CGDisplayIsAsleep(id) == 0,
              CGDisplayIsInMirrorSet(id) == 0, let uuid = DisplayCatalog.identity(id) else { return nil }
        return Self(id: id, uuid: uuid, bounds: CGDisplayBounds(id), rotation: CGDisplayRotation(id))
    }

    // 窗口组虽有屏幕编号，却只展示部分窗口。不能把隐藏区域映射到桌面。
    static func verified(for request: StreamRequest, contentSize: CGSize,
                         read: (CGDirectDisplayID) -> Self?) -> Self? {
        guard case let .screen(id) = request.source, let display = read(id), display.id == id,
              !display.bounds.isEmpty, display.bounds.size == contentSize,
              request.bound(display: display.uuid, owners: [:]) == request else { return nil }
        return display
    }
}

struct StreamPointer: Equatable {
    static let hint = "⌘ 点按或右键定位原屏指针，只移动，不点击。"

    let source: StreamPointerSource
    let point: CGPoint

    init?(source: StreamPointerSource, at location: CGPoint, view: CGRect, flipped: Bool,
          drawable: CGSize, frame: CIImage, style: StreamImage) {
        let desktop = source.bounds
        let input = frame.extent
        guard view.contains(location), drawable.width > 0, drawable.height > 0,
              !input.isEmpty, !input.isInfinite, desktop.width >= 1, desktop.height >= 1,
              style.crop?.isValid != false, StreamImage.zoomRange.contains(style.zoom) else { return nil }

        // 采集尺寸按比例取整。若帧比例已改变，不能再按原屏宽高反算。
        let factor = max(input.width, input.height) / max(desktop.width, desktop.height)
        guard abs(input.width - factor * desktop.width) <= 1,
              abs(input.height - factor * desktop.height) <= 1 else { return nil }

        // AppKit 以点计，Metal 和 Core Image 以像素计。按实际纹理大小换算两轴。
        let canvas = CGRect(origin: .zero, size: drawable)
        let y = flipped ? view.maxY - location.y : location.y - view.minY
        let pixel = CGPoint(x: (location.x - view.minX) * drawable.width / view.width,
                            y: y * drawable.height / view.height)
        let selected = style.selection(in: frame)
        let turn = selected.orientationTransform(for: style.orientation)
        let placement = style.transform(from: selected.extent.applying(turn), to: canvas)
        let transform = turn.concatenating(placement)
        let picture = selected.extent.applying(transform)
        // 翻转视图的上边界可点，下边界属于黑边。不能沿用 CGRect 的下闭上开区间。
        let insideY = flipped ? pixel.y > picture.minY && pixel.y <= picture.maxY
                              : pixel.y >= picture.minY && pixel.y < picture.maxY
        guard pixel.x >= picture.minX, pixel.x < picture.maxX, insideY else { return nil }
        let original = pixel.applying(transform.inverted())

        // Quartz 桌面原点在主屏左上。翻转后的边缘只能落在原屏最后一点内。
        let xRatio = (original.x - input.minX) / input.width
        let yRatio = (input.maxY - original.y) / input.height
        guard (0...1).contains(xRatio), (0...1).contains(yRatio) else { return nil }
        self.source = source
        point = CGPoint(x: min(desktop.maxX - 1, desktop.minX + xRatio * desktop.width),
                        y: min(desktop.maxY - 1, desktop.minY + yRatio * desktop.height))
    }

    func move(ifCurrent current: Self?, read: (CGDirectDisplayID) -> StreamPointerSource?,
              warp: (CGPoint) -> CGError) -> Bool {
        guard self == current, read(source.id) == source else { return false }
        return warp(point) == .success
    }
}
