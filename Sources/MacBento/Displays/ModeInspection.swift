/**
 * [INPUT]: 模式浏览器打开时读取 CoreGraphics 可用模式、IOKit 标志与旧版渲染像素编码。
 * [OUTPUT]: ModeInspection 按完整模式合并同档报告。只保留一致的每通道位数和共有标志。
 * [POS]: 显示模式的只读补充信息。独立于外屏传输格式，不改变收藏、试用或恢复使用的身份。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics
import Foundation
import IOKit.graphics

struct ModeInspection: Equatable {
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

    mutating func merge(_ other: Self) {
        if flags != other.flags || depth != other.depth || other.ambiguous { ambiguous = true }
        flags &= other.flags
        if depth != other.depth { depth = nil }
    }

    static func read(_ screen: DisplayInfo) -> [DisplayMode: Self] {
        read(screen, identity: DisplayCatalog.identity) { id in
            DisplayCatalog.available(id).map { source in
                (DisplayMode(source), Self(flags: source.ioFlags, encoding: source.pixelEncoding as String?))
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
