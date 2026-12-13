/**
 * [INPUT]: 读取 AppKit 的摄像头两侧区域、CoreGraphics 的安全模式与原生标志，以及 DisplayInfo 快照。
 * [OUTPUT]: CameraArea 给虚拟屏提供已知面板的下方高度。实体屏要求同宽、同刷新率、同像素密度的完整高度与摄像头下方模式。
 * [POS]: Advanced 的只读模式匹配。写入与超时恢复复用 Displays 的 ModeTrial。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import IOKit.graphics

struct CameraArea: Equatable {
    let full, below: DisplayMode

    // MARK: - 关闭顶部区域后，AppKit 会失去摄像头两侧的可用矩形。
    // 只接受苹果已公布的内建屏原生尺寸，不能通过某个缩放选项推断硬件。
    private static let panelHeights = [2560: 1664, 2880: 1864, 3024: 1964, 3456: 2234]

    static func belowCameraHeight(width: Int, height: Int) -> Int? {
        guard panelHeights[width] == height else { return nil }
        return width * 10 / 16
    }

    init?(display: DisplayInfo, native: DisplayMode, safeModes: [DisplayMode], cameraAreasVisible: Bool) {
        let current = display.current
        guard display.builtIn, Self.belowCameraHeight(width: native.pixelWidth, height: native.pixelHeight) != nil,
              current.width > 0, current.height > 0,
              current.pixelWidth == current.width || current.pixelWidth == current.width * 2 else { return nil }
        let density = current.pixelWidth / current.width
        let compatible = Set(safeModes.filter {
            $0.width == current.width && $0.pixelWidth == current.pixelWidth &&
            $0.milliHz == current.milliHz && $0.pixelHeight == $0.height * density
        })
        // 缩放后的逻辑高度会取整。例如 1710 宽的 16:10 桌面高 1068。
        func match(_ expected: Double) -> DisplayMode? {
            let found = compatible.filter { abs(Double($0.height) - expected) < 1 }
            return found.count == 1 ? found.first : nil
        }
        guard let full = match(Double(current.width) * Double(native.pixelHeight) / Double(native.pixelWidth)),
              let below = match(Double(current.width) * 10 / 16),
              full.height > below.height, current == full || current == below,
              !cameraAreasVisible || current == full else { return nil }
        self.full = full
        self.below = below
    }

    // MARK: - 界面展示和用户切换前分别核对一次，避开热插拔与镜像变更。
    @MainActor static func inspect(_ display: DisplayInfo) -> Self? {
        let id = display.id
        guard display.builtIn, DisplayCatalog.isOnline(id), CGDisplayIsBuiltin(id) == 1,
              CGDisplayIsActive(id) == 1, CGDisplayIsInMirrorSet(id) == 0, CGDisplayRotation(id) == 0,
              DisplayCatalog.identity(id) == display.uuid, let current = CGDisplayCopyDisplayMode(id),
              DisplayMode(current) == display.current,
              let panel = NSScreen.screens.first(where: {
                  $0.deviceDescription[.init("NSScreenNumber")] as? UInt32 == id
              }) else { return nil }
        let valid = UInt32(kDisplayModeValidFlag | kDisplayModeSafeFlag)
        // ModeTrial 按系统顺序取首个描述相同的模式。这里保留相同顺序。
        var seen = Set<DisplayMode>()
        let available = DisplayCatalog.available(id).filter { seen.insert(DisplayMode($0)).inserted }
        let safe = available.filter { $0.ioFlags & valid == valid }
        guard let native = safe.first(where: { $0.ioFlags & UInt32(kDisplayModeNativeFlag) != 0 }) else {
            return nil
        }
        let visible = panel.safeAreaInsets.top > 0 &&
            panel.auxiliaryTopLeftArea?.isEmpty == false && panel.auxiliaryTopRightArea?.isEmpty == false
        return Self(display: display, native: DisplayMode(native), safeModes: safe.map(DisplayMode.init),
                    cameraAreasVisible: visible)
    }
}
