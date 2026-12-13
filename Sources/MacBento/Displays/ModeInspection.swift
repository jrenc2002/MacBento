/**
 * [INPUT]: 按需读取 CoreGraphics 模式描述的每通道位数与 RGB 编码。IOKit 标志单独读取。
 * [OUTPUT]: ModeInspection 按完整模式合并同档报告。只保留一致的每通道位数和共有标志。
 * [POS]: 浏览器和脚本共用的只读补充信息。独立于外屏传输格式，不改变收藏、试用或恢复使用的身份。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics
import Foundation
import IOKit.graphics

struct ModeInspection: Equatable, Codable {
    private var flags: UInt32
    private(set) var depth: Int?
    private(set) var ambiguous = false

    var isNative: Bool { has(kDisplayModeNativeFlag) }
    var isDefault: Bool { has(kDisplayModeDefaultFlag) }
    var hasWarning: Bool { !has(kDisplayModeValidFlag) || !has(kDisplayModeSafeFlag) }

    var labels: [String] {
        var items: [String] = []
        if isDefault { items.append("系统默认") }
        if isNative { items.append("原生模式") }
        if has(kDisplayModeInterlacedFlag) { items.append("隔行") }
        if has(kDisplayModeStretchedFlag) { items.append("拉伸") }
        if !has(kDisplayModeValidFlag) { items.append("缺少有效标志") }
        if !has(kDisplayModeSafeFlag) { items.append("缺少安全标志") }
        if ambiguous { items.append("同档报告有差异") }
        return items
    }

    private func has(_ flag: Int) -> Bool { flags & UInt32(flag) != 0 }

    init(flags: UInt32, encoding: String?) {
        self.flags = flags
        // 仅解释 IOKit 定义的直接 RGB 格式。总像素大小还包括填充位。
        switch encoding {
        case IO16BitDirectPixels: depth = 5
        case IO32BitDirectPixels: depth = 8
        case kIO30BitDirectPixels: depth = 10
        case kIO64BitDirectPixels, kIO16BitFloatPixels: depth = 16
        case kIO32BitFloatPixels: depth = 32
        default: depth = nil
        }
    }

    // MARK: - 旧 pixelEncoding 会将十位 RGB 报成八位。仅接受同一模式描述中互相印证的两个字段。
    init(_ source: CGDisplayMode) {
        self.init(flags: source.ioFlags, report: String(describing: source))
    }

    init(flags: UInt32, report: String) {
        let lines = report.split(separator: "\n")
        func field(_ key: String) -> Substring? {
            var value: Substring?
            for line in lines {
                let item = line.drop(while: { $0 == " " || $0 == "\t" })
                guard item.hasPrefix(key) else { continue }
                let suffix = item.dropFirst(key.count)
                guard value == nil, suffix.hasPrefix(" = "), suffix.last == ";" else { return nil }
                value = suffix.dropFirst(3).dropLast()
            }
            return value
        }
        guard let bits = field("BitsPerSample").flatMap({ Int($0) }),
              let rgb = field("PixelEncoding"), rgb.first == "\"", rgb.last == "\"" else {
            self.init(flags: flags, encoding: nil)
            return
        }
        self.init(flags: flags, encoding: String(rgb.dropFirst().dropLast()))
        if depth != bits { depth = nil }
    }

    mutating func merge(_ other: Self) {
        if flags != other.flags || depth != other.depth || other.ambiguous { ambiguous = true }
        flags &= other.flags
        if depth != other.depth { depth = nil }
    }

    static func read(_ screen: DisplayInfo) -> [DisplayMode: Self] {
        read(screen, identity: DisplayCatalog.identity) { id in
            DisplayCatalog.available(id).map { source in
                (DisplayMode(source), Self(source))
            }
        }
    }

    static func read(_ screen: DisplayInfo, identity: (CGDirectDisplayID) -> String?,
                     fetch: (CGDirectDisplayID) -> [(DisplayMode, Self)]) -> [DisplayMode: Self] {
        guard identity(screen.id) == screen.uuid else { return [:] }
        let rows = fetch(screen.id)
        guard identity(screen.id) == screen.uuid else { return [:] }
        return Dictionary(rows, uniquingKeysWith: { first, next in
            var shared = first
            shared.merge(next)
            return shared
        })
    }
}
