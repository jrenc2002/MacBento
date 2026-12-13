/**
 * [INPUT]: DisplayCatalog 提供桌面与设备身份。Core Graphics 提供全局坐标、唤醒与镜像状态。
 * [OUTPUT]: CaptureDisplay 为整屏任务锁定一个桌面。启动前和桌面变化时复核同一份快照。
 * [POS]: 面板、快捷键和系统采集进程共用目标规则。只允许选择镜像源，不用副屏序号推测设备。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit

struct CaptureDisplay: Identifiable, Hashable {
    let id: CGDirectDisplayID
    let uuid, name: String
    let frame: CGRect
    let primary, mirrored: Bool

    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    @MainActor static func current() -> [Self] {
        DisplayCatalog.screens(includeModes: false).compactMap { screen in
            let id = screen.id
            let frame = CGDisplayBounds(id)
            guard DisplayCatalog.isOnline(id), CGDisplayIsActive(id) == 1, CGDisplayIsAsleep(id) == 0,
                  CGDisplayMirrorsDisplay(id) == kCGNullDirectDisplay, CapturePlan.canCapture(frame) else { return nil }
            return Self(id: id, uuid: screen.uuid, name: screen.name, frame: frame,
                        primary: screen.primary, mirrored: CGDisplayIsInMirrorSet(id) == 1)
        }
    }

    // 排列顺序可以变化。编号、身份、桌面边界、主屏和镜像状态必须与点击时相同。
    func available(in displays: [Self]) -> Bool {
        guard id != kCGNullDirectDisplay, !uuid.isEmpty, CapturePlan.canCapture(frame),
              displays.contains(self) else { return false }
        return displays.filter { $0.uuid == uuid || $0.id == id || !$0.frame.intersection(frame).isEmpty }.count == 1
    }

    static func target(_ action: CaptureAction, from origin: CapturePlan.Origin,
                       selected: Self?, displays: [Self]) throws -> Self? {
        guard action.wholeScreen else { return nil }
        let target = origin == .quick ? displays.first(where: \.primary) : selected
        guard let target, target.available(in: displays) else { throw CaptureError.displayChanged }
        return target
    }

    var title: String {
        let prefix = primary ? "主屏 · " : ""
        let suffix = mirrored ? " · 镜像组" : ""
        return prefix + name + suffix
    }
}
