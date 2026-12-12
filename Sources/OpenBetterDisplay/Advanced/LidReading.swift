/**
 * [INPUT]: 从 Apple 内置铰链传感器读取角度，从 IOPMrootDomain 读取合盖和禁用睡眠标志。
 * [OUTPUT]: LidReading 保留角度和电源服务原值。LidSensor 按需打开，可在启用模拟合盖期间复用。
 * [POS]: Advanced 的只读输入。屏幕在线状态与盖子角度分开，不从外接屏推断合盖。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation
import IOKit.hid

struct LidReading: Equatable, Encodable {
    let angle: Int?
    let powerClosed: Bool?
    let sleepDisabled: Bool?
    let closed: Bool?

    init(angle: Int?, powerClosed: Bool?, sleepDisabled: Bool? = nil) {
        self.angle = angle
        self.powerClosed = powerClosed
        self.sleepDisabled = sleepDisabled
        if let angle {
            closed = angle == 0
        } else if powerClosed == false && sleepDisabled == true {
            // 实机合盖时该组合仍会出现。没有角度就不能据此判定开盖。
            closed = nil
        } else {
            closed = powerClosed
        }
    }

    static func read(angle: Int? = LidSensor()?.degrees()) -> Self {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != IO_OBJECT_NULL else { return Self(angle: angle, powerClosed: nil) }
        defer { IOObjectRelease(service) }
        func flag(_ key: String) -> Bool? {
            IORegistryEntryCreateCFProperty(service, key as CFString, nil, 0)?.takeRetainedValue() as? Bool
        }
        return Self(angle: angle, powerClosed: flag("AppleClamshellState"), sleepDisabled: flag("SleepDisabled"))
    }
}

// MARK: - 只匹配内置角度传感器。此处不订阅键盘、触控板或其他输入设备。
final class LidSensor {
    private let manager: IOHIDManager
    private let device: IOHIDDevice

    static func decode(_ report: [UInt8]) -> Int? {
        guard report.count == 3, report[0] == 1 else { return nil }
        let degrees = Int(report[1]) | (Int(report[2]) << 8)
        return degrees <= 180 ? degrees : nil
    }

    init?() {
        let manager = IOHIDManagerCreate(nil, 0)
        let match: [String: Any] = ["VendorID": 0x05ac, "ProductID": 0x8104,
                                    "PrimaryUsagePage": 0x20, "PrimaryUsage": 0x8a, "Built-In": true]
        IOHIDManagerSetDeviceMatching(manager, match as CFDictionary)
        guard IOHIDManagerOpen(manager, 0) == kIOReturnSuccess else { return nil }
        guard let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>,
              devices.count == 1, let sensor = devices.first else {
            IOHIDManagerClose(manager, 0)
            return nil
        }
        self.manager = manager
        device = sensor
    }

    deinit { IOHIDManagerClose(manager, 0) }

    func degrees() -> Int? {
        var report = [UInt8](repeating: 0xff, count: 3)
        var count = report.count
        guard IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, 1, &report, &count) == kIOReturnSuccess,
              count == report.count else { return nil }
        return Self.decode(report)
    }
}
