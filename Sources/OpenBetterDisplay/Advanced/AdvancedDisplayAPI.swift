/**
 * [INPUT]: 依赖 DisplayCatalog 的在线状态、身份和 CoreGraphics 配置事务，动态探测 CoreDisplay、MonitorPanel 和 SkyLight。
 * [OUTPUT]: 提供虚拟设备判定、系统 EDID、设备路径、能力快照、配置读写与缺失内建屏的恢复入口。
 * [POS]: Advanced 的系统边界。DisplayTrial 只保留设备身份与设置值，不持有易过期的系统对象。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit

struct AdvancedDisplayError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct DisplayReferenceMode: Identifiable {
    let id: UInt64
    let name: String
}

struct AdvancedCapabilities {
    var angle: Int32?
    var canRotate = false
    var hdr: Bool?
    var canSetHDR = false
    var referenceModes: [DisplayReferenceMode] = []
    var selectedMode: UInt64?
    var disconnectReason: String?
    var peakHeadroom: CGFloat?
}

struct DisplayEndpoint: Equatable {
    let id: CGDirectDisplayID
    let uuid: String
    let name: String
}

enum AdvancedSetting: Equatable {
    case rotation(Int32)
    case hdr(Bool)
    case reference(UInt64)
    case connected(Bool)
}

// MARK: - 仅对签名完全匹配的系统对象调用选择器
@MainActor
private struct MonitorPanelAccess {
    private static let framework = dlopen(
        "/System/Library/PrivateFrameworks/MonitorPanel.framework/MonitorPanel", RTLD_LAZY | RTLD_LOCAL
    )
    private let screen: NSObject

    private static func method(_ target: AnyObject, _ key: String, _ encoding: String) -> Method? {
        guard let type = object_getClass(target),
              let method = class_getInstanceMethod(type, NSSelectorFromString(key)),
              let actual = method_getTypeEncoding(method), String(cString: actual) == encoding else { return nil }
        return method
    }

    init?(_ id: CGDirectDisplayID) {
        typealias Shared = @convention(c) (AnyObject, Selector) -> Unmanaged<NSObject>?
        typealias Lookup = @convention(c) (AnyObject, Selector, Int32) -> Unmanaged<NSObject>?
        guard Self.framework != nil, let type = NSClassFromString("MPDisplayMgr"),
              let factory = Self.method(type, "sharedMgr", "@16@0:8") else { return nil }
        let shared = unsafeBitCast(method_getImplementation(factory), to: Shared.self)
        guard let manager = shared(type, method_getName(factory))?.takeUnretainedValue(),
              let lookup = Self.method(manager, "displayWithID:", "@20@0:8i16") else { return nil }
        let find = unsafeBitCast(method_getImplementation(lookup), to: Lookup.self)
        guard let match = find(manager, method_getName(lookup), Int32(bitPattern: id))?.takeUnretainedValue(),
              Self.number(match, "displayID", "i")?.uint32Value == id else { return nil }
        screen = match
    }

    private static func number(_ object: NSObject, _ key: String, _ type: String = "B") -> NSNumber? {
        guard method(object, key, type + "16@0:8") != nil else { return nil }
        return object.value(forKey: key) as? NSNumber
    }

    private static func object(_ target: NSObject, _ key: String) -> NSObject? {
        guard method(target, key, "@16@0:8") != nil else { return nil }
        return target.value(forKey: key) as? NSObject
    }

    var canRotate: Bool {
        Self.number(screen, "canChangeOrientation")?.boolValue == true &&
        Self.method(screen, "setOrientation:", "v20@0:8i16") != nil
    }

    var canSetHDR: Bool {
        Self.number(screen, "hasHDRModes")?.boolValue == true &&
        Self.method(screen, "setPreferHDRModes:", "v20@0:8B16") != nil
    }

    var activePreset: UInt64? {
        guard let preset = Self.object(screen, "activePreset") else { return nil }
        return Self.number(preset, "presetIndex", "Q")?.uint64Value
    }

    private var presets: [(mode: DisplayReferenceMode, object: NSObject)] {
        guard Self.number(screen, "hasPresets")?.boolValue == true,
              Self.method(screen, "setActivePreset:", "B24@0:8@16") != nil,
              let list = Self.object(screen, "presets") as? [NSObject] else { return [] }
        return list.compactMap { preset in
            guard Self.number(preset, "isValid")?.boolValue == true,
                  let id = Self.number(preset, "presetIndex", "Q")?.uint64Value,
                  let name = Self.object(preset, "presetName") as? String else { return nil }
            return (DisplayReferenceMode(id: id, name: name), preset)
        }
    }

    var referenceModes: [DisplayReferenceMode] { presets.map(\.mode) }

    func set(_ value: AdvancedSetting) throws {
        switch value {
        case let .rotation(degrees) where canRotate && [0, 90, 180, 270].contains(degrees):
            screen.setValue(NSNumber(value: degrees), forKey: "orientation")
        case let .hdr(enabled) where canSetHDR:
            screen.setValue(NSNumber(value: enabled), forKey: "preferHDRModes")
        case let .reference(id):
            typealias Setter = @convention(c) (AnyObject, Selector, AnyObject) -> Bool
            guard let preset = presets.first(where: { $0.mode.id == id }),
                  let method = Self.method(screen, "setActivePreset:", "B24@0:8@16") else {
                throw AdvancedDisplayError("显示器已不支持这个参考模式。")
            }
            let write = unsafeBitCast(method_getImplementation(method), to: Setter.self)
            guard write(screen, method_getName(method), preset.object) else {
                throw AdvancedDisplayError("系统拒绝了参考模式切换。")
            }
        default:
            throw AdvancedDisplayError("当前显示器不支持此设置。")
        }
    }
}

// MARK: - 系统能力与连接事务
@MainActor
enum AdvancedDisplayAPI {
    private typealias Query = @convention(c) (CGDirectDisplayID) -> UInt8
    private typealias CopyInfo = @convention(c) (CGDirectDisplayID) -> Unmanaged<CFDictionary>?
    private typealias SetEnabled = @convention(c) (CGDisplayConfigRef, CGDirectDisplayID, Bool) -> CGError
    private typealias List = @convention(c) (UInt32, UnsafeMutablePointer<UInt32>, UnsafeMutablePointer<UInt32>) -> CGError
    private static let core = dlopen("/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", RTLD_LAZY)
    private static let sky = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static let setEnabled: SetEnabled? = symbol(sky, "SLSConfigureDisplayEnabled")
    private static let list: List? = symbol(sky, "SLSGetDisplayList")
    private static let copyInfo: CopyInfo? = symbol(core, "CoreDisplay_DisplayCreateInfoDictionary")
    private static let supportsHDR: Query? = symbol(core, "CoreDisplay_Display_SupportsHDRMode")
    private static let hdrEnabled: Query? = symbol(core, "CoreDisplay_Display_IsHDRModeEnabled")

    private static func symbol<T>(_ library: UnsafeMutableRawPointer?, _ key: String) -> T? {
        guard let library, let ptr = dlsym(library, key) else { return nil }
        return unsafeBitCast(ptr, to: T.self)
    }

    private static func screen(_ id: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first { ($0.deviceDescription[.init("NSScreenNumber")] as? NSNumber)?.uint32Value == id }
    }

    static func endpoint(_ id: CGDirectDisplayID) -> DisplayEndpoint? {
        guard DisplayCatalog.isOnline(id), let uuid = DisplayCatalog.identity(id) else { return nil }
        return DisplayEndpoint(id: id, uuid: uuid, name: screen(id)?.localizedName ?? "显示器 \(id)")
    }

    // NSScreen 只列出可放置窗口的桌面。断开或镜像的内建屏仍可留在系统清单里。
    static func missingBuiltIn(among desktops: [DisplayInfo]) -> BuiltInRecovery? {
        guard !desktops.contains(where: \.builtIn) else { return nil }
        for id in allDisplayIDs() where CGDisplayIsBuiltin(id) == 1 {
            guard let uuid = DisplayCatalog.identity(id),
                  !desktops.contains(where: { $0.id == id || $0.uuid == uuid }) else { continue }
            return BuiltInRecovery(id: id, uuid: uuid, builtIn: Int32(truncatingIfNeeded: CGDisplayIsBuiltin(id)),
                                   online: Int32(truncatingIfNeeded: CGDisplayIsOnline(id)),
                                   mirrored: Int32(truncatingIfNeeded: CGDisplayIsInMirrorSet(id)),
                                   closed: BuiltInRecovery.lidClosed(), canEnable: setEnabled != nil)
        }
        return nil
    }

    static func reconnectBuiltIn(_ target: DisplayEndpoint) throws {
        guard let current = missingBuiltIn(among: DisplayCatalog.screens(includeModes: false)),
              current.target == target, current.state == .disconnected else {
            throw AdvancedDisplayError("内建显示屏的状态已改变。请打开屏盖并重新检测。")
        }
        try configure(target.id, enabled: true)
    }

    static func isVirtual(_ id: CGDirectDisplayID) -> Bool? {
        guard DisplayCatalog.isOnline(id) else { return nil }
        if CGDisplayIsBuiltin(id) == 1 { return false }
        guard let info = copyInfo?(id)?.takeRetainedValue() as? [String: Any] else { return nil }
        return virtualState(info)
    }

    nonisolated static func virtualState(_ info: [String: Any]) -> Bool? {
        if info["kCGDisplayIsAirPlay"] as? Bool == true || info["kCGDisplayIsSidecar"] as? Bool == true {
            return true
        }
        if let flag = info["kCGDisplayIsVirtualDevice"] as? Bool { return flag }
        return isPhysicalDisplay(info) ? false : nil
    }

    static func systemEDID(_ id: CGDirectDisplayID) -> Data? {
        guard DisplayCatalog.isOnline(id) else { return nil }
        if let info = copyInfo?(id)?.takeRetainedValue() as? [String: Any],
           let bytes = info["IODisplayEDID"] as? Data, !bytes.isEmpty { return bytes }
        return MonitorIdentity(display: id).portEDID(for: id)
    }

    static func signalPath(_ id: CGDirectDisplayID) -> String? {
        guard DisplayCatalog.isOnline(id),
              let info = copyInfo?(id)?.takeRetainedValue() as? [String: Any],
              isPhysicalDisplay(info) else { return nil }
        return info["IODisplayLocation"] as? String
    }

    static func snapshot(_ id: CGDirectDisplayID) -> AdvancedCapabilities {
        guard DisplayCatalog.isOnline(id) else { return .init(disconnectReason: "显示器已离线。") }
        let panel = MonitorPanelAccess(id)
        let mirrored = CGDisplayIsInMirrorSet(id) != 0
        let hdr = readHDR(id)
        let modes = panel?.referenceModes ?? []
        return .init(angle: Int32(CGDisplayRotation(id).rounded()), canRotate: !mirrored && panel?.canRotate == true,
                     hdr: hdr, canSetHDR: !mirrored && hdr != nil && panel?.canSetHDR == true,
                     referenceModes: modes, selectedMode: modes.isEmpty ? nil : panel?.activePreset,
                     disconnectReason: disconnectReason(id),
                     peakHeadroom: screen(id)?.maximumPotentialExtendedDynamicRangeColorComponentValue)
    }

    private static func readHDR(_ id: CGDirectDisplayID) -> Bool? {
        guard supportsHDR?(id) == 1, let result = hdrEnabled?(id) else { return nil }
        return result != 0
    }

    static func current(_ type: AdvancedSetting, on target: DisplayEndpoint) -> AdvancedSetting? {
        guard let id = onlineID(target) else { return type.isConnection ? .connected(false) : nil }
        switch type {
        case .connected: return .connected(true)
        case .rotation: return .rotation(Int32(CGDisplayRotation(id).rounded()))
        case .hdr: return readHDR(id).map(AdvancedSetting.hdr)
        case .reference: return MonitorPanelAccess(id)?.activePreset.map(AdvancedSetting.reference)
        }
    }

    static func apply(_ value: AdvancedSetting, to target: DisplayEndpoint) throws {
        if value == .connected(true) {
            guard onlineID(target) == nil else { return }
            let ids = allDisplayIDs()
            guard let id = ids.first(where: { DisplayCatalog.identity($0) == target.uuid })
                ?? ids.first(where: { $0 == target.id && DisplayCatalog.identity($0) == nil }) else {
                throw AdvancedDisplayError("系统找不到原来的屏幕。请重新插拔信号线，或退出应用恢复连接。")
            }
            return try configure(id, enabled: true)
        }
        guard let id = onlineID(target) else { throw AdvancedDisplayError("原来的显示器已离线。") }
        if value == .connected(false) {
            if let reason = disconnectReason(id) { throw AdvancedDisplayError(reason) }
            return try configure(id, enabled: false)
        }
        guard let panel = MonitorPanelAccess(id) else { throw AdvancedDisplayError("系统未提供显示设置接口。") }
        try panel.set(value)
    }

    static func onlineID(_ target: DisplayEndpoint) -> CGDirectDisplayID? {
        if DisplayCatalog.isOnline(target.id), DisplayCatalog.identity(target.id) == target.uuid {
            return target.id
        }
        return allDisplayIDs().first { DisplayCatalog.isOnline($0) && DisplayCatalog.identity($0) == target.uuid }
    }

    private static func allDisplayIDs() -> [CGDirectDisplayID] {
        guard let list else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: 128)
        var count: UInt32 = 0
        guard list(UInt32(ids.count), &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }

    private static func disconnectReason(_ id: CGDirectDisplayID) -> String? {
        guard setEnabled != nil, allDisplayIDs().contains(id), endpoint(id) != nil else {
            return "系统未提供可恢复的断开接口。"
        }
        guard CGDisplayIsInMirrorSet(id) == 0 else { return "请先取消镜像。" }
        if CGDisplayIsBuiltin(id) != 0, isBaseM3 {
            return "基础款 M3 的内建屏存在无法重新点亮的问题。请使用合盖模式。"
        }
        guard CGDisplayIsActive(id) == 1, CGDisplayIsAsleep(id) == 0 else { return "请先唤醒显示器。" }
        guard hasVisibleDisplay(except: id) else { return "需要另一台已点亮、独立显示的实体屏。" }
        return nil
    }

    // 基础款 M3 将内建屏链路复用于第二个外接屏，断开后有重启才能恢复的记录。
    private static var isBaseM3: Bool {
        var bytes = [CChar](repeating: 0, count: 128)
        var size = bytes.count
        guard sysctlbyname("machdep.cpu.brand_string", &bytes, &size, nil, 0) == 0 else { return false }
        return String(cString: bytes) == "Apple M3"
    }

    static func hasVisibleDisplay(except id: CGDirectDisplayID) -> Bool {
        NSScreen.screens.contains { screen in
            guard let other = (screen.deviceDescription[.init("NSScreenNumber")] as? NSNumber)?.uint32Value,
                  other != id, CGDisplayIsActive(other) == 1, DisplayCatalog.isOnline(other),
                  CGDisplayIsAsleep(other) == 0, CGDisplayIsInMirrorSet(other) == 0 else { return false }
            if CGDisplayIsBuiltin(other) != 0 { return true }
            guard let info = copyInfo?(other)?.takeRetainedValue() as? [String: Any] else { return false }
            return isPhysicalDisplay(info)
        }
    }

    nonisolated static func isPhysicalDisplay(_ info: [String: Any]) -> Bool {
        guard info["kCGDisplayIsVirtualDevice"] as? Bool != true,
              info["kCGDisplayIsAirPlay"] as? Bool != true,
              info["kCGDisplayIsSidecar"] as? Bool != true else { return false }
        return (info["IODisplayEDID"] as? Data)?.count ?? 0 >= 128 ||
               (info["IODisplayLocation"] as? String)?.hasPrefix("IOService:") == true
    }

    private static func configure(_ id: CGDirectDisplayID, enabled: Bool) throws {
        var configuration: CGDisplayConfigRef?
        guard let setEnabled, CGBeginDisplayConfiguration(&configuration) == .success, let configuration else {
            throw AdvancedDisplayError("系统无法开始切换连接。")
        }
        let result = setEnabled(configuration, id, enabled)
        guard result == .success else {
            CGCancelDisplayConfiguration(configuration)
            throw AdvancedDisplayError("系统拒绝切换连接（\(result.rawValue)）。")
        }
        let status = CGCompleteDisplayConfiguration(configuration, .forAppOnly)
        guard status == .success else { throw AdvancedDisplayError("切换连接失败（\(status.rawValue)）。") }
    }
}

private extension AdvancedSetting {
    var isConnection: Bool {
        if case .connected = self { return true }
        return false
    }
}
