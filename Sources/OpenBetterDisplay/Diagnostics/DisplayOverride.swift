/**
 * [INPUT]: 接收目标显示器的厂商和产品编号、可选 EDID 与 HiDPI 逻辑尺寸。
 * [OUTPUT]: DisplayOverride 生成供保存的 XML 属性列表。
 * [POS]: Diagnostics 的导出边界。在此校验目标与内容，不写系统目录。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct DisplayOverride {
    struct Size: Hashable {
        let width: Int
        let height: Int

        init?(width: Int, height: Int) {
            let validSide = 1...Int(UInt32.max / 2)
            guard validSide.contains(width), validSide.contains(height) else { return nil }
            self.width = width
            self.height = height
        }

        // scale-resolutions 使用大端的双倍像素尺寸和显示模式标志。
        var encoded: Data {
            let words: [UInt32] = [UInt32(width * 2), UInt32(height * 2), 1, 0x0020_0000]
            return words.map(\.bigEndian).withUnsafeBytes { Data($0) }
        }
    }

    enum Issue: String, LocalizedError {
        case missingTarget = "无法确认当前显示器的厂商和产品编号。"
        case missingContent = "请添加分辨率或勾选识别数据。"
        case invalidData = "识别数据未通过校验，不能用于覆盖文件。"
        case mismatch = "识别数据与当前屏幕的厂商或产品编号不匹配。"
        var errorDescription: String? { rawValue }
    }

    let vendor: UInt32
    let product: UInt32

    func validate(_ record: EDIDRecord?) throws {
        guard (1...0xffff).contains(vendor), product <= 0xffff else { throw Issue.missingTarget }
        guard let record else { return }
        guard record.problems.isEmpty else { throw Issue.invalidData }
        guard record.vendor == vendor, record.product == product else { throw Issue.mismatch }
    }

    func encode(record: EDIDRecord?, sizes: [Size]) throws -> Data {
        try validate(record)
        guard record != nil || !sizes.isEmpty else { throw Issue.missingContent }
        var values: [String: Any] = ["DisplayVendorID": vendor, "DisplayProductID": product]
        if let record { values["IODisplayEDID"] = record.data }
        if !sizes.isEmpty { values["scale-resolutions"] = sizes.map(\.encoded) }
        return try PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0)
    }
}
