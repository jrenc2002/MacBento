/**
 * [INPUT]: 读取虚拟屏模式、VirtualSize、VirtualScaleRange 和关联规则。
 * [OUTPUT]: VirtualProfile 按首选比例校验范围和物理尺寸，合并有效模式。VirtualLink 计算连接条件。
 * [POS]: 纯数据层。未关联的配置保留原有启动偏好，不受其他屏幕影响。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct VirtualMode: Codable, Hashable {
    var width: UInt32
    var height: UInt32
    var refreshRate: Double

    func problem(hiDPI: Bool) -> String? {
        let maximum: UInt32 = hiDPI ? 8192 : 16384
        guard (200...maximum).contains(width), (200...maximum).contains(height) else {
            return "宽度和高度须在 200 至 \(maximum) 之间。"
        }
        guard (1...240).contains(refreshRate) else { return "刷新率须在 1 至 240 Hz 之间。" }
        return nil
    }
}

// MARK: - UUID 决定关联关系。保留设备名称用于离线编辑。

struct VirtualLink: Codable, Equatable {
    var members: [String: String] = [:]
    var requireAll = false

    var configured: Bool { !members.isEmpty }

    func matches(_ online: [String: String]) -> Bool {
        guard configured else { return false }
        if requireAll { return members.keys.allSatisfy { online[$0] != nil } }
        return members.keys.contains { online[$0] != nil }
    }
}

struct VirtualProfile: Identifiable, Codable, Equatable {
    let id: UInt32
    var name: String
    var width: UInt32 = 1920
    var height: UInt32 = 1080
    var hiDPI = true
    var refreshRate: Double = 60
    var restoreOnLaunch = false
    var includeScaledModes = true
    var customModes: [VirtualMode] = []
    var link = VirtualLink()
    var size: VirtualSize = .automatic
    var scaleRange: VirtualScaleRange?

    var scale: UInt32 { hiDPI ? 2 : 1 }
    var primary: VirtualMode { VirtualMode(width: width, height: height, refreshRate: refreshRate) }
    var physicalSize: VirtualSize.Resolved? { size.resolve(primary: primary, hiDPI: hiDPI) }

    var automaticModes: [VirtualMode] {
        guard includeScaledModes, primary.problem(hiDPI: hiDPI) == nil else { return [] }
        let manual = Set(customModes)
        return primary.scaled(in: scaleRange).filter { $0.problem(hiDPI: hiDPI) == nil && !manual.contains($0) }
    }

    var modes: [VirtualMode] { [primary] + customModes + automaticModes }

    var problem: String? {
        if id == 0 { return "序列号无效。请重新添加。" }
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "请输入名称。" }
        if let reason = primary.problem(hiDPI: hiDPI) { return reason }
        if physicalSize == nil { return "请检查尺寸或像素密度。物理宽高须在 1 至 65535 毫米之间。" }
        if includeScaledModes, let reason = scaleRange?.problem(for: primary) { return reason }
        var seen: Set<VirtualMode> = [primary]
        for (index, mode) in customModes.enumerated() {
            if let reason = mode.problem(hiDPI: hiDPI) { return "自定模式 \(index + 1) 的\(reason)" }
            if !seen.insert(mode).inserted { return "自定模式 \(index + 1) 与已有模式重复。" }
        }
        return nil
    }

    var pixels: String {
        "\(UInt64(width) * UInt64(scale)) × \(UInt64(height) * UInt64(scale))"
    }
}

// MARK: - 保留原有序列号和启动偏好，旧配置不自动添加新模式。

extension VirtualProfile {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UInt32.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        width = try values.decode(UInt32.self, forKey: .width)
        height = try values.decode(UInt32.self, forKey: .height)
        hiDPI = try values.decode(Bool.self, forKey: .hiDPI)
        refreshRate = try values.decode(Double.self, forKey: .refreshRate)
        restoreOnLaunch = try values.decode(Bool.self, forKey: .restoreOnLaunch)
        includeScaledModes = try values.decodeIfPresent(Bool.self, forKey: .includeScaledModes) ?? false
        customModes = try values.decodeIfPresent([VirtualMode].self, forKey: .customModes) ?? []
        link = try values.decodeIfPresent(VirtualLink.self, forKey: .link) ?? VirtualLink()
        size = try values.decodeIfPresent(VirtualSize.self, forKey: .size) ?? .automatic
        scaleRange = try values.decodeIfPresent(VirtualScaleRange.self, forKey: .scaleRange)
    }
}
