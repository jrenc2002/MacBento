/**
 * [INPUT]: 接收硬件或文件中的 EDID，由 Hardware 的 MonitorIdentity 识别设备。
 * [OUTPUT]: EDIDRecord 提供校验结果、完整产品名、基本色度、输入接口、时序及 CTAExtension 记录的每个 HDMI 物理地址。
 * [POS]: Diagnostics 的无状态解析器。界面和命令行共用报告，导出保留原始字节。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct EDIDRecord {
    enum Issue: String, LocalizedError {
        case invalidSize = "文件长度必须是 128 字节的整数倍，最多 32 KB。"
        case invalidHeader = "文件头不符合 EDID 标准。请打开显示器的二进制识别文件。"
        var errorDescription: String? { rawValue }
    }

    private static let blockSize = 128
    static let maximumSize = blockSize * 256
    let data: Data
    let vendor: UInt32
    let product: UInt32
    let serial: UInt32
    let manufacturer: String
    let name: String?
    let firstTiming: String?
    let hdrFormats: [String]
    private(set) var hdmiAddresses: [UInt16] = []
    let problems: [String]
    let details: [(String, String)]

    init(_ data: Data) throws {
        guard (Self.blockSize...Self.maximumSize).contains(data.count),
              data.count.isMultiple(of: Self.blockSize) else { throw Issue.invalidSize }
        guard let identity = MonitorIdentity(uncheckedEDID: data) else { throw Issue.invalidHeader }
        let bytes = [UInt8](data)
        self.data = Data(bytes)
        vendor = identity.vendor
        product = identity.product
        serial = identity.serial
        manufacturer = Self.manufacturerCode(vendor)
        var warnings: [String] = []
        let count = bytes.count / Self.blockSize
        if count != Int(bytes[126]) + 1 {
            warnings.append("声明了 \(bytes[126]) 个扩展块，实际有 \(count - 1) 个。")
        }
        let descriptors = stride(from: 54, to: 126, by: 18).map { Array(bytes[$0..<($0 + 18)]) }
        name = descriptors.compactMap(Self.displayName).first
        var timings = descriptors.compactMap(Self.timing)
        var rows = Self.colorFields(bytes)
        var formats = Set<String>()
        for index in 0..<count {
            let offset = index * Self.blockSize
            let block = bytes[offset..<(offset + Self.blockSize)]
            if block.reduce(UInt8(0), &+) != 0 {
                warnings.append("第 \(index + 1) 块的校验和错误。")
            }
            guard index > 0 else { continue }
            if block.first == 0x02 {
                guard let cta = CTAExtension(Array(block)) else {
                    warnings.append("第 \(index + 1) 块的 CTA 数据长度无效。")
                    continue
                }
                formats.formUnion(cta.hdrFormats)
                hdmiAddresses += cta.hdmiAddresses
                timings += cta.descriptors.compactMap(Self.timing)
                rows += cta.fields.map { ("CTA \(index) · " + $0.0, $0.1) }
            } else {
                let tag = bytes[offset]
                let kind = tag == 0x70 ? "DisplayID" : String(format: "类型 0x%02X", tag)
                rows.append(("扩展块 \(index)", kind))
            }
        }
        hdrFormats = formats.sorted()
        problems = warnings
        firstTiming = timings.first
        for (index, value) in timings.enumerated().dropFirst() {
            rows.append(("详细时序 \(index + 1)", value))
        }
        details = rows
    }

    // MARK: - 报告

    var fields: [(String, String)] { summary + details }

    var summary: [(String, String)] {
        let year = 1990 + Int(data[17])
        var rows: [(String, String)] = [
            ("名称", name ?? "未提供"),
            ("厂商", String(format: "%@ · 0x%04X", manufacturer, vendor)),
            ("产品编号", String(format: "0x%04X", product)),
            ("序列号", serial == 0 ? "未提供" : String(serial)),
            (data[16] == 255 ? "型号年份" : "生产年份", String(year)),
            ("EDID 版本", "\(data[18]).\(data[19])"),
            ("输入信号", data[20] & 0x80 == 0 ? "模拟" : "数字")
        ]
        if data[21] > 0, data[22] > 0 {
            rows.append(("面板尺寸", "\(data[21]) × \(data[22]) 厘米"))
        }
        if let firstTiming { rows.append(("首组详细时序", firstTiming)) }
        if !hdrFormats.isEmpty { rows.append(("HDR 格式", hdrFormats.joined(separator: "、"))) }
        rows.append(("原始数据", "\(data.count) 字节 · \(data.count / Self.blockSize - 1) 个扩展块"))
        rows.append(("数据校验", problems.isEmpty ? "通过" : problems.joined(separator: " ")))
        return rows
    }

    var hexDump: String {
        stride(from: 0, to: data.count, by: 16).map { start in
            let line = data[start..<(start + 16)].map { String(format: "%02X", $0) }.joined(separator: " ")
            return String(format: "%04X  ", start) + line
        }.joined(separator: "\n")
    }

    // MARK: - 基本块

    private static func manufacturerCode(_ id: UInt32) -> String {
        [10, 5, 0].map { shift -> String in
            let value = (id >> shift) & 31
            guard (1...26).contains(value), let scalar = UnicodeScalar(value + 64) else { return "?" }
            return String(scalar)
        }.joined()
    }

    private static func displayName(_ descriptor: [UInt8]) -> String? {
        guard descriptor.starts(with: [0, 0, 0, 0xfc, 0]) else { return nil }
        // 允许换行或零填充。若名称中间出现非法字节，不能将前缀用作另一台屏幕的名称。
        let bytes = descriptor.dropFirst(5).prefix { $0 != 10 && $0 != 0 }
        guard bytes.allSatisfy({ (32...126).contains($0) }) else { return nil }
        let text = String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : text
    }

    private static func timing(_ d: [UInt8]) -> String? {
        let clockHz = (Int(d[0]) + Int(d[1]) * 256) * 10_000
        let width = Int(d[2]) + Int(d[4] >> 4) * 256
        let height = Int(d[5]) + Int(d[7] >> 4) * 256
        let blankX = Int(d[3]) + Int(d[4] & 15) * 256
        let blankY = Int(d[6]) + Int(d[7] & 15) * 256
        guard clockHz > 0, width > 0, height > 0 else { return nil }
        let interlaced = d[17] & 0x80 != 0
        let totalLines = Double(height + blankY) + (interlaced ? 0.5 : 0)
        let hz = Double(clockHz) / Double(width + blankX) / totalLines
        let lines = interlaced ? "\(2 * height)i" : String(height)
        return "\(width) × \(lines) · " + String(format: "%.2f Hz", hz)
    }

    // MARK: - 基本色度与输入接口

    private static func colorFields(_ bytes: [UInt8]) -> [(String, String)] {
        var rows = [(String, String)]()
        let input = bytes[20]
        // EDID 1.3 的数字接口标志与 1.4 的接口、位深字段不通用。
        if bytes[18] == 1, bytes[19] == 4, input & 0x80 != 0 {
            let interfaces = ["", "DVI", "HDMI-A", "HDMI-B", "MDDI", "DisplayPort"]
            let kind = Int(input & 15)
            if (1..<interfaces.count).contains(kind) { rows.append(("声明接口", interfaces[kind])) }
            let code = Int(input >> 4) & 7
            if (1...6).contains(code) { rows.append(("每通道位深", "\(4 + 2 * code) 位")) }
            var formats = ["RGB 4:4:4"]
            if bytes[24] & 8 != 0 { formats.append("YCbCr 4:4:4") }
            if bytes[24] & 16 != 0 { formats.append("YCbCr 4:2:2") }
            rows.append(("颜色格式", formats.joined(separator: "、")))
        }
        if bytes[23] != 255 {
            rows.append(("默认伽马", String(format: "%.2f", 1 + Double(bytes[23]) / 100)))
        }
        if bytes[24] & 4 != 0 { rows.append(("默认色彩空间", "sRGB")) }

        // 每个坐标由 8 个高位与打包在第 25、26 字节内的 2 个低位组成。
        func coordinate(_ i: Int) -> Double {
            let low = bytes[25 + i / 4] >> (6 - 2 * (i % 4)) & 3
            return Double(Int(bytes[27 + i]) * 4 + Int(low)) / 1024
        }
        for (i, name) in ["红原色", "绿原色", "蓝原色", "白点"].enumerated() {
            let x = coordinate(2 * i)
            let y = coordinate(2 * i + 1)
            if x != 0 || y != 0 {
                rows.append((name, String(format: "x %.4f · y %.4f", x, y)))
            }
        }
        return rows
    }
}
