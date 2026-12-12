/**
 * [INPUT]: 接收厂商和产品编号、可选 EDID、逻辑尺寸与缩放格式。
 * [OUTPUT]: DisplayOverride 以型号确定系统覆盖文件路径。生成标准与高分辨率模式的属性列表。
 * [POS]: 诊断导出与型号缩放共用编码器。只校验和编码，不写系统目录。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation
import IOKit.graphics

struct DisplayOverride: Equatable {
    enum Encoding {
        case standard, compatible, highDensity

        var flags: [UInt32] {
            switch self {
            case .standard: [1]
            case .compatible: [1, UInt32(kDisplayModeValidForMirroringFlag)]
            case .highDensity: [9, UInt32(kDisplayModeValidForMirroringFlag | kDisplayModeValidForHiResFlag)]
            }
        }
    }

    struct Size: Hashable {
        let width: Int
        let height: Int

        init?(width: Int, height: Int) {
            let validSide = 1...Int(UInt32.max / 2)
            guard validSide.contains(width), validSide.contains(height) else { return nil }
            self.width = width
            self.height = height
        }

        var label: String { "\(width) × \(height)" }

        // scale-resolutions 逐字使用大端次序。HiDPI 在两个方向各渲染两倍。
        func encoded(as format: Encoding) -> Data {
            let density = format == .standard ? 1 : 2
            let words = [UInt32(width * density), UInt32(height * density)] + format.flags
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

    var vendorFolder: String { String(format: "DisplayVendorID-%x", vendor) }
    var fileName: String { String(format: "DisplayProductID-%x", product) }
    var installURL: URL {
        URL(fileURLWithPath: "/Library/Displays/Contents/Resources/Overrides", isDirectory: true)
            .appendingPathComponent(vendorFolder).appendingPathComponent(fileName)
    }

    func validate(_ record: EDIDRecord?) throws {
        guard (1...0xffff).contains(vendor), product <= 0xffff else { throw Issue.missingTarget }
        guard let record else { return }
        guard record.problems.isEmpty else { throw Issue.invalidData }
        guard record.vendor == vendor, record.product == product else { throw Issue.mismatch }
    }

    func encode(record: EDIDRecord?, sizes: [Size], formats: [Encoding] = [.compatible],
                name: String? = nil) throws -> Data {
        try validate(record)
        let label = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let modes = sizes.flatMap { size in formats.map { size.encoded(as: $0) } }
        guard record != nil || !modes.isEmpty || !label.isEmpty else { throw Issue.missingContent }
        var values: [String: Any] = ["DisplayVendorID": vendor, "DisplayProductID": product]
        if !label.isEmpty { values["DisplayProductName"] = label }
        if let record { values["IODisplayEDID"] = record.data }
        if !modes.isEmpty { values["scale-resolutions"] = modes }
        return try PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0)
    }
}
