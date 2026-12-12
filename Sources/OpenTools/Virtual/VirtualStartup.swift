/**
 * [INPUT]: VirtualBridge 持有新连接。CoreGraphics 提供在线状态、序列号和实际模式。
 * [OUTPUT]: VirtualConnection 在连接时对齐一次首选模式。超时或身份不符时回报原因。
 * [POS]: 只在本次创建的虚拟屏上启用首选模式。断开后不保留连接，不干预以后的用户切换。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics
import Foundation
import VirtualBridge

protocol VirtualConnection: AnyObject {
    var displayID: UInt32 { get }
    @MainActor func start(_ profile: VirtualProfile, failure: @escaping @MainActor (String) -> Void)
}

extension OTLVirtualConnection: VirtualConnection {
    @MainActor
    func start(_ profile: VirtualProfile, failure: @escaping @MainActor (String) -> Void) {
        let id = displayID
        let width = Int(profile.width), height = Int(profile.height), scale = Int(profile.scale)
        let preferred = DisplayMode(width: width, height: height, pixelWidth: width * scale,
                                    pixelHeight: height * scale, milliHz: Int((profile.refreshRate * 1000).rounded()))
        // macOS 按像素密度选择初始桌面。模式列表的首项不一定是当前桌面。
        Task { @MainActor [weak self] in
            var submitted = false
            let deadline = ContinuousClock.now.advanced(by: .seconds(5))
            while ContinuousClock.now < deadline {
                guard self != nil else { return }
                if DisplayCatalog.isOnline(id), let mode = CGDisplayCopyDisplayMode(id) {
                    guard CGDisplayIsBuiltin(id) == 0, CGDisplayIsInMirrorSet(id) == 0,
                          CGDisplayVendorNumber(id) == 0x3C44, CGDisplayModelNumber(id) == 1,
                          CGDisplaySerialNumber(id) == profile.id else {
                        failure("虚拟屏身份或镜像状态已改变，未切换首选模式。")
                        return
                    }
                    if DisplayMode(mode) == preferred { return }
                    if !submitted, AdvancedDisplayAPI.isVirtual(id) == true,
                       let desired = DisplayCatalog.available(id).first(where: { DisplayMode($0) == preferred }) {
                        guard CGDisplaySetDisplayMode(id, desired, nil) == .success else {
                            failure("系统拒绝虚拟屏首选模式。请在概览中选择可用模式。")
                            return
                        }
                        submitted = true
                    }
                }
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            }
            if self != nil { failure("未能确认虚拟屏首选模式。请检查概览中的实际分辨率。") }
        }
    }
}
