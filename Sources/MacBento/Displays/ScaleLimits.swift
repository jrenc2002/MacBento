/**
 * [INPUT]: 每块显示器独立的四个桌面边界。空字段放开该侧，输入期间保留草稿。
 * [OUTPUT]: ScaleLimits 只筛选已有缩放档位，保留当前模式。无效的持久化数据不限制档位。
 * [POS]: 概览、菜单和缩放键共用同一组逻辑尺寸。与系统配置生成范围和精确模式列表分离。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct ScaleLimits: Codable, Equatable, Hashable {
    var minWidth = ""
    var minHeight = ""
    var maxWidth = ""
    var maxHeight = ""
    var enabled = true

    static func key(_ uuid: String) -> String { "scaleLimits." + uuid }
    static func load(_ uuid: String, from defaults: UserDefaults = .standard) -> Self {
        decode(defaults.data(forKey: key(uuid)))
    }
    static func decode(_ data: Data?) -> Self {
        guard let data, let limits = try? JSONDecoder().decode(Self.self, from: data),
              limits.issue == nil else { return Self() }
        return limits
    }
    var encoded: Data? {
        guard issue == nil, !empty else { return nil }
        return try? JSONEncoder().encode(self)
    }
    var empty: Bool { [minWidth, minHeight, maxWidth, maxHeight].allSatisfy(\.isEmpty) }
    var active: Bool { enabled && !empty && issue == nil }

    var issue: String? {
        for text in [minWidth, minHeight, maxWidth, maxHeight] where !text.isEmpty {
            guard text.utf8.count <= 10, text.utf8.allSatisfy({ (48...57).contains($0) }),
                  let value = Int32(text), value > 0 else { return "请填写正整数，或留空取消该项限制。" }
        }
        if let low = Int(minWidth), let high = Int(maxWidth), low >= high { return "最小宽度须小于最大宽度。" }
        if let low = Int(minHeight), let high = Int(maxHeight), low >= high { return "最小高度须小于最大高度。" }
        return nil
    }

    func filtered(_ steps: [DisplayMode], current: DisplayMode) -> [DisplayMode] {
        guard active else { return steps }
        let widths = (Int(minWidth) ?? 1)...(Int(maxWidth) ?? Int.max)
        let heights = (Int(minHeight) ?? 1)...(Int(maxHeight) ?? Int.max)
        return steps.filter { $0 == current || (widths.contains($0.width) && heights.contains($0.height)) }
    }
}
