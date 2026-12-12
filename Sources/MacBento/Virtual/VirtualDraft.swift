/**
 * [INPUT]: 以 VirtualProfile 构造可编辑的模式、物理尺寸和百分比文本。
 * [OUTPUT]: VirtualDraft 保留未完成输入，生成预览配置并统一切换方向。
 * [POS]: 供 VirtualEditor 使用。旋转时交换输入原文，不丢弃暂时无效的数字。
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

struct VirtualDraft {
    enum Unit: String, CaseIterable {
        case automatic = "自动"
        case inches = "对角线（英寸）"
        case ppi = "像素密度（PPI）"
    }

    var profile: VirtualProfile
    var primary: VirtualModeDraft
    var additions: [VirtualModeDraft]
    private(set) var unit: Unit
    var amount: String
    var useRange: Bool
    var start, end, step: String

    init(_ profile: VirtualProfile) {
        self.profile = profile
        primary = VirtualModeDraft(profile.primary)
        additions = profile.customModes.map(VirtualModeDraft.init)
        switch profile.size {
        case .automatic: (unit, amount) = (.automatic, "")
        case .inches(let inches): (unit, amount) = (.inches, String(inches))
        case .pixelsPerInch(let ppi): (unit, amount) = (.ppi, String(ppi))
        }
        useRange = profile.scaleRange != nil
        let range = profile.scaleRange ?? VirtualScaleRange()
        start = String(range.start)
        end = String(range.end)
        step = String(range.step)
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
        result.scaleRange = useRange ? VirtualScaleRange(
            start: UInt32(start) ?? 0, end: UInt32(end) ?? 0, step: UInt32(step) ?? 0
        ) : nil
        if !result.includeScaledModes, result.scaleRange?.problem != nil { result.scaleRange = nil }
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
