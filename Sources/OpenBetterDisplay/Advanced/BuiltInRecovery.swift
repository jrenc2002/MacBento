/**
 * [INPUT]: 读取系统完整清单中的内建屏、镜像状态和电源服务的合盖标志。
 * [OUTPUT]: BuiltInRecovery 表示未进入活动桌面的内建屏及其可执行操作。
 * [POS]: 只用于恢复入口。发现设备不会把它加入本应用退出时的恢复列表。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics
import IOKit
import Foundation

struct BuiltInRecovery: Equatable {
    enum State: String {
        case disconnected = "已断开"
        case closed = "屏盖已合上"
        case mirrored = "镜像显示"
        case unavailable = "暂不可用"
    }

    let target: DisplayEndpoint
    let state: State

    init?(id: CGDirectDisplayID, uuid: String?, builtIn: Int32, online: Int32, mirrored: Int32,
          closed: Bool?, canEnable: Bool) {
        guard builtIn > 0, online >= 0, let uuid, !uuid.isEmpty else { return nil }
        target = DisplayEndpoint(id: id, uuid: uuid, name: "内建显示屏")
        if closed == true { state = .closed }
        else if online > 0 && mirrored > 0 { state = .mirrored }
        else if online == 0 && mirrored == 0 && canEnable { state = .disconnected }
        else { state = .unavailable }
    }

    static func lidClosed() -> Bool? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }
        return IORegistryEntryCreateCFProperty(service, "AppleClamshellState" as CFString, nil, 0)?
            .takeRetainedValue() as? Bool
    }
}
