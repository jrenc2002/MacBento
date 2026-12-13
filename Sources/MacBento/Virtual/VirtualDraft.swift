/**
 * [INPUT]: 从 VirtualProfile 读取显示参数。复制时由 VirtualStore 提供新序列号与现有配置。
 * [OUTPUT]: VirtualDraft 生成可编辑预览。副本只继承显示参数，建议独立名称，默认仅保存。
 * [POS]: 供 VirtualEditor 使用。编辑目的随草稿传递，不写入保存的配置。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct VirtualModeDraft: Identifiable {
    let id = UUID()
    var width: String
    var height: String
    var rate: String

    init(_ mode: VirtualMode) {
        width = String(mode.width)
        height = String(mode.height)
        rate = String(mode.refreshRate)
    }

    var mode: VirtualMode {
        VirtualMode(width: UInt32(width) ?? 0, height: UInt32(height) ?? 0,
                    refreshRate: Double(rate.replacingOccurrences(of: ",", with: ".")) ?? 0)
    }

    mutating func rotate() {
        (width, height) = (height, width)
    }
}

struct VirtualDraft: Identifiable {
    enum Purpose: String {
        case create = "添加虚拟显示器"
        case edit = "编辑虚拟显示器"
        case copy = "复制虚拟显示器"
    }

    enum Unit: String, CaseIterable {
        case automatic = "自动"
        case inches = "对角线（英寸）"
        case ppi = "像素密度（PPI）"
    }

    let purpose: Purpose
    var id: UInt32 { profile.id }
    var connectByDefault: Bool { purpose != .copy && !profile.link.configured }
    var profile: VirtualProfile
    var primary: VirtualModeDraft
    var additions: [VirtualModeDraft]
    private(set) var unit: Unit
    var amount: String
    var spacing: VirtualScaleRange.Unit?
    var multiple: String
    var start, end, step: String

    init(_ profile: VirtualProfile, purpose: Purpose = .edit) {
        self.profile = profile
        self.purpose = purpose
        primary = VirtualModeDraft(profile.primary)
        additions = profile.customModes.map(VirtualModeDraft.init)
        switch profile.size {
        case .automatic: (unit, amount) = (.automatic, "")
        case .inches(let inches): (unit, amount) = (.inches, String(inches))
        case .pixelsPerInch(let ppi): (unit, amount) = (.ppi, String(ppi))
        }
        spacing = profile.scaleRange.map { $0.unit ?? .percent }
        let range = profile.scaleRange ?? VirtualScaleRange()
        start = String(range.start)
        end = String(range.end)
        step = spacing == .multiple ? "10" : String(range.step)
        multiple = spacing == .multiple ? String(range.step) : "2"
    }

    // MARK: - 只复制显示参数。关联与启动选项沿用新建配置的默认值。

    init(copying source: VirtualProfile, id: UInt32, among profiles: [VirtualProfile]) {
        let names = Set(profiles.map { Self.nameKey($0.name) })
        let base = source.name.trimmingCharacters(in: .whitespacesAndNewlines) + " 副本"
        var name = base
        var number = 2
        while names.contains(Self.nameKey(name)) {
            name = "\(base) \(number)"
            number += 1
        }
        self.init(VirtualProfile(
            id: id, name: name, width: source.width, height: source.height,
            hiDPI: source.hiDPI, refreshRate: source.refreshRate,
            includeScaledModes: source.includeScaledModes, customModes: source.customModes,
            size: source.size, scaleRange: source.scaleRange
        ), purpose: .copy)
    }

    func copyProblem(among profiles: [VirtualProfile]) -> String? {
        guard purpose == .copy else { return nil }
        if profiles.contains(where: { $0.id == id }) { return "序列号已被使用。请重新复制。" }
        let key = Self.nameKey(profile.name)
        if profiles.contains(where: { Self.nameKey($0.name) == key }) { return "已有同名虚拟屏。请换个名称。" }
        return nil
    }

    private static func nameKey(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    var preview: VirtualProfile {
        var result = profile
        result.name = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let mode = primary.mode
        result.width = mode.width
        result.height = mode.height
        result.refreshRate = mode.refreshRate
        result.customModes = additions.map(\.mode)
        let value = Double(amount.replacingOccurrences(of: ",", with: ".")) ?? 0
        switch unit {
        case .automatic: result.size = .automatic
        case .inches: result.size = .inches(value)
        case .ppi: result.size = .pixelsPerInch(value)
        }
        result.scaleRange = spacing.map { unit in
            VirtualScaleRange(start: UInt32(start) ?? 0, end: UInt32(end) ?? 0,
                              step: UInt32(unit == .multiple ? multiple : step) ?? 0,
                              unit: unit == .multiple ? .multiple : nil)
        }
        if !result.includeScaledModes, result.scaleRange?.problem(for: result.primary) != nil { result.scaleRange = nil }
        return result
    }

    mutating func setUnit(_ newUnit: Unit) {
        guard unit != newUnit else { return }
        let previous = preview.physicalSize
        unit = newUnit
        switch newUnit {
        case .automatic: amount = ""
        case .inches: amount = String(previous?.inches ?? 27)
        case .ppi: amount = String(previous?.pixelsPerInch ?? 220)
        }
    }

    mutating func rotate() {
        primary.rotate()
        for index in additions.indices { additions[index].rotate() }
    }

    mutating func setPrimary(width: Int, height: Int) {
        let current = primary.mode
        if current.width != current.height, width != height,
           (current.width > current.height) != (width > height) { rotate() }
        primary.width = String(width)
        primary.height = String(height)
    }
}
