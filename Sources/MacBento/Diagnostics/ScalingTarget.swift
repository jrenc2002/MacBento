/**
 * [INPUT]: 从 DisplayCatalog 核对编号和 UUID，用 AdvancedDisplayAPI 与 IOKit 确认系统直连屏。
 * [OUTPUT]: ScalingTarget.connectedModel 轻量核对直连型号与身份。inspect 核实型号、原生尺寸、转向和同型号屏幕。snapshot 同时返回本轮的桌面模式。
 * [POS]: Diagnostics 的只读设备快照。向 ScalingPlan 提供面板依据，不用当前桌面猜测原生尺寸。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics
import IOKit
import IOKit.graphics

struct ScalingTarget: Equatable {
    let model: DisplayOverride
    let native: DisplayOverride.Size?
    let rotated: Bool
    let matchingNames: [String]

    @MainActor static func inspect(_ display: DisplayInfo, screens: [DisplayInfo]) -> ScalingTarget? {
        snapshot(display, screens: screens)?.target
    }

    @MainActor static func snapshot(_ display: DisplayInfo, screens: [DisplayInfo])
        -> (target: ScalingTarget, modes: [DisplayMode])? {
        let id = display.id
        guard let model = connectedModel(display) else { return nil }
        let angle = CGDisplayRotation(id)
        let modes = DisplayCatalog.available(id).map { (DisplayMode($0), $0.ioFlags) }
        let candidates = screens.compactMap { other -> (DisplayInfo, DisplayOverride)? in
            if other.id == id { return (other, model) }
            guard let otherModel = connectedModel(other) else { return nil }
            return (other, otherModel)
        }
        // 枚举期间设备可被拔出，系统还会复用显示编号。
        guard CGDisplayRotation(id) == angle, connectedModel(display) == model else { return nil }
        guard let target = resolve(display, candidates: candidates, angle: angle, modes: modes) else { return nil }
        return (target, modes.map(\.0) + [display.current])
    }

    // MARK: - 型号和连接

    @MainActor static func connectedModel(_ display: DisplayInfo) -> DisplayOverride? {
        let id = display.id
        guard id != kCGNullDirectDisplay, DisplayCatalog.isOnline(id), CGDisplayIsActive(id) == 1,
              CGDisplayIsBuiltin(id) == (display.builtIn ? 1 : 0),
              DisplayCatalog.identity(id) == display.uuid else { return nil }
        let model = DisplayOverride(vendor: CGDisplayVendorNumber(id), product: CGDisplayModelNumber(id))
        guard supports(model, builtIn: display.builtIn, virtual: AdvancedDisplayAPI.isVirtual(id),
                       mirrored: CGDisplayIsInMirrorSet(id) != 0,
                       path: AdvancedDisplayAPI.signalPath(id), nativeDriver: isNativeDriver) else { return nil }
        return model
    }

    static func supports(_ model: DisplayOverride, builtIn: Bool, virtual: Bool?, mirrored: Bool,
                         path: String?, nativeDriver: (String) -> Bool) -> Bool {
        guard virtual == false, !mirrored, (1..<0xffff).contains(model.vendor),
              (1..<0xffff).contains(model.product), model.product != UInt32(kDisplayProductIDGeneric) else {
            return false
        }
        if builtIn { return true }
        guard let path, path.hasPrefix("IOService:/"), !path.lowercased().contains("displaylink") else {
            return false
        }
        return nativeDriver(path)
    }

    // 外屏即使提供 EDID，也要能指向系统图形驱动。沿 Intel 显示节点向上查找帧缓冲。
    private static func isNativeDriver(_ path: String) -> Bool {
        var entry = IORegistryEntryCopyFromPath(kIOMainPortDefault, path as CFString)
        while entry != 0 {
            let current = entry
            defer { IOObjectRelease(current) }
            if IOObjectConformsTo(current, "IOMobileFramebuffer") != 0 ||
                IOObjectConformsTo(current, "IOFramebuffer") != 0 { return true }
            guard IORegistryEntryGetParentEntry(current, kIOServicePlane, &entry) == KERN_SUCCESS else {
                return false
            }
        }
        return false
    }

    // MARK: - 以未旋转的渲染像素合并刷新率和密度不同的原生模式

    static func resolve(_ display: DisplayInfo, candidates: [(DisplayInfo, DisplayOverride)],
                        angle: Double, modes: [(DisplayMode, UInt32)]) -> Self? {
        guard [0, 90, 180, 270].contains(angle),
              let (_, model) = candidates.first(where: {
                  $0.0.id == display.id && $0.0.uuid == display.uuid && $0.0.builtIn == display.builtIn
              }) else { return nil }
        let rotated = angle == 90 || angle == 270
        let sizes = Set(modes.compactMap { mode, flags -> DisplayOverride.Size? in
            guard flags & UInt32(kDisplayModeNativeFlag) != 0 else { return nil }
            return .init(width: rotated ? mode.pixelHeight : mode.pixelWidth,
                         height: rotated ? mode.pixelWidth : mode.pixelHeight)
        })
        var seen = Set([display.id])
        let names = candidates.compactMap { other, candidate -> String? in
            guard candidate == model, seen.insert(other.id).inserted else { return nil }
            return other.name
        }
        return Self(model: model, native: sizes.count == 1 ? sizes.first : nil,
                    rotated: rotated, matchingNames: names)
    }
}
