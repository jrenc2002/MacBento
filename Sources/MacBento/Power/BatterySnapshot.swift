/**
 * [INPUT]: IOKit.ps 提供系统电源快照和内建电池字段。驱动详情由 BatteryDetail 单独读取。
 * [OUTPUT]: BatterySnapshot.current 给菜单和详情页提供同一刻的电量、充电状态、估时和健康状态。
 * [POS]: Power 只读边界。排除外接电源设备。区分没有电池、读取失败和单项缺测。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation
import IOKit.ps

struct BatterySnapshot: Equatable {
    enum Status: String {
        case absent = "未检测到内建电池"
        case unavailable = "无法读取电源信息"
        case unknown = "电源状态未提供"
        case battery = "电池供电"
        case connected = "已接通电源"
        case idle = "已接通电源，未充电"
        case charging = "正在充电"
        case charged = "已充满"
    }

    let status: Status
    let percent: Int?
    let estimate: String?
    let health: String?

    var hasBattery: Bool { status != .absent && status != .unavailable }

    var menuTitle: String? {
        guard hasBattery else { return nil }
        guard let percent else { return "电量未提供 · \(status.rawValue)" }
        return "电池 \(percent)% · \(status.rawValue)"
    }

    init(sources: [[String: Any]]?) {
        guard let battery = sources?.first(where: {
            $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType && $0[kIOPSIsPresentKey] as? Bool != false
        }) else {
            status = sources == nil ? .unavailable : .absent
            percent = nil
            estimate = nil
            health = nil
            return
        }

        if let current = Self.integer(battery[kIOPSCurrentCapacityKey]),
           let maximum = Self.integer(battery[kIOPSMaxCapacityKey]),
           maximum > 0, (0...maximum).contains(current) {
            percent = Int((Double(current) * 100 / Double(maximum)).rounded())
        } else {
            percent = nil
        }

        // MARK: - 充放电切换时两个估时字段会共存，按供电来源和充电标志选取。
        let charging = battery[kIOPSIsChargingKey] as? Bool
        switch battery[kIOPSPowerSourceStateKey] as? String {
        case kIOPSACPowerValue:
            if charging == true {
                status = .charging
                estimate = Self.duration(battery[kIOPSTimeToFullChargeKey], label: "预计充满")
            } else {
                if battery[kIOPSIsChargedKey] as? Bool == true { status = .charged }
                else { status = charging == false ? .idle : .connected }
                estimate = nil
            }
        case kIOPSBatteryPowerValue:
            status = .battery
            estimate = charging == false ? Self.duration(battery[kIOPSTimeToEmptyKey], label: "预计可用") : nil
        default:
            status = .unknown
            estimate = nil
        }
        health = Self.healthDescription(battery)
    }

    static func integer(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        return number as? Int
    }

    private static func duration(_ value: Any?, label: String) -> String {
        guard let minutes = integer(value), minutes >= -1 else { return "\(label)时间未提供" }
        if minutes == -1 { return "系统正在估算时间" }
        if minutes == 0 { return "\(label)不足 1 分钟" }
        let hours = minutes / 60, rest = minutes % 60
        let parts = [hours > 0 ? "\(hours) 小时" : nil, rest > 0 ? "\(rest) 分钟" : nil]
        return label + " " + parts.compactMap { $0 }.joined(separator: " ")
    }

    private static func healthDescription(_ battery: [String: Any]) -> String? {
        switch battery[kIOPSBatteryHealthConditionKey] as? String {
        case kIOPSCheckBatteryValue: return "建议检修"
        case kIOPSPermanentFailureValue: return "需要更换"
        default: break
        }
        switch battery[kIOPSBatteryHealthKey] as? String {
        case kIOPSGoodValue: return "正常"
        case kIOPSFairValue: return "容量下降"
        case kIOPSPoorValue: return "供电能力不足"
        default: return nil
        }
    }

    // MARK: - 菜单、快捷指令和系统通知只读电源快照。
    @MainActor static var current: Self {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let devices = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else {
            return Self(sources: nil)
        }
        let sources = devices.compactMap {
            IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any]
        }
        if sources.count < devices.count && !sources.contains(where: {
            $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
        }) { return Self(sources: nil) }
        return Self(sources: sources)
    }
}
