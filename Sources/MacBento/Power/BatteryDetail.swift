/**
 * [INPUT]: AppleSmartBattery 上报原始容量、电压、电流和循环次数。IOKit.ps 返回适配器功率。
 * [OUTPUT]: BatteryDetail 保留本次读数，按满充和设计容量计算比例。供电状态和电流同向才估算电池功率。
 * [POS]: Power 详情与趋势共用的驱动边界。与菜单电量、系统健康状态分离。不缓存驱动对象，不导出设备身份。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation
import IOKit.ps
import IOKit.pwr_mgt

struct BatteryDetail {
    enum Flow: String {
        case charging = "充电"
        case discharging = "放电"
        case idle = "无电流"
    }

    let sampledAt = Date()
    let cycles: Int?
    let remainingMAh: Int?
    let fullMAh: Int?
    let designMAh: Int?
    let millivolts: Int?
    let milliamps: Int?
    let adapterWatts: Int?
    let flow: Flow?

    var designRatio: Double? {
        guard let fullMAh, let designMAh else { return nil }
        return Double(fullMAh) / Double(designMAh)
    }

    var estimatedWatts: Double? {
        guard flow != nil, let millivolts, let milliamps else { return nil }
        return abs(Double(millivolts) * Double(milliamps)) / 1_000_000
    }

    // MARK: - 顶层或 BatteryData 均可提供容量。跳过百分数字段 CurrentCapacity 和 MaxCapacity。
    init(status: BatterySnapshot.Status, properties: [String: Any], adapter: Any? = nil) {
        let data = properties["BatteryData"] as? NSDictionary
        func number(_ value: Any?, allowZero: Bool = false) -> Int? {
            guard let value = BatterySnapshot.integer(value),
                  value >= (allowZero ? 0 : 1), value < Int(UInt16.max) else { return nil }
            return value
        }

        cycles = number(properties[kIOPMPSCycleCountKey], allowZero: true)
        remainingMAh = number(properties["AppleRawCurrentCapacity"], allowZero: true)
            ?? number(data?["AppleRawCurrentCapacity"], allowZero: true)
            ?? number(data?["RemainingCapacity"], allowZero: true)
        fullMAh = number(properties["AppleRawMaxCapacity"])
            ?? number(data?["AppleRawMaxCapacity"])
            ?? number(data?["FullChargeCapacity"])
        designMAh = number(properties[kIOPMPSDesignCapacityKey]) ?? number(data?[kIOPMPSDesignCapacityKey])
        millivolts = number(properties[kIOPMPSVoltageKey])
        milliamps = Self.signedCurrent(properties[kIOPMPSAmperageKey])
        adapterWatts = number(adapter)

        switch (status, milliamps) {
        case let (.charging, value?) where value > 0: flow = .charging
        case let (.battery, value?) where value < 0: flow = .discharging
        case (.idle, 0), (.charged, 0), (.connected, 0): flow = .idle
        default: flow = nil
        }
    }

    // 驱动会把负电流按 32 位或 64 位无符号整数封装。只接受能表示为有符号毫安数的值。
    private static func signedCurrent(_ raw: Any?) -> Int? {
        guard let value = raw as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID() else { return nil }
        let signed: Int64
        if let integer = value as? Int32 {
            signed = Int64(integer)
        } else if let bits = value as? UInt32 {
            signed = Int64(Int32(bitPattern: bits))
        } else if let bits = value as? UInt64 {
            signed = Int64(bitPattern: bits)
        } else {
            return nil
        }
        guard let current = Int16(exactly: signed), current != .min else { return nil }
        return Int(current)
    }

    // MARK: - 只在页面可见时读取。点击刷新与展开趋势使用相同入口。本机缺失的字段保留为空。
    @MainActor static func read(for snapshot: BatterySnapshot) -> Self? {
        guard snapshot.hasBattery else { return nil }
        let device = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        var fields: [String: Any] = [:]
        if device != IO_OBJECT_NULL {
            defer { IOObjectRelease(device) }
            let keys = [kIOPMPSCycleCountKey, kIOPMPSVoltageKey, kIOPMPSAmperageKey, kIOPMPSDesignCapacityKey,
                        "AppleRawCurrentCapacity", "AppleRawMaxCapacity", "BatteryData"]
            for key in keys {
                fields[key] = IORegistryEntryCreateCFProperty(device, key as CFString, nil, 0)?.takeRetainedValue()
            }
        }
        let adapter = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as NSDictionary?
        return Self(status: snapshot.status, properties: fields, adapter: adapter?[kIOPSPowerAdapterWattsKey])
    }
}
