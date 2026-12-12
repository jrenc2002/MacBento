/**
 * [INPUT]: 接收硬件或文件中的 EDID，由 Hardware 的 MonitorIdentity 识别设备。
 * [OUTPUT]: EDIDRecord 保留原始字节，提供校验结果与可读的识别报告。
 * [POS]: Diagnostics 的无状态解析器。界面与覆盖文件共用校验结果。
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
    let problems: [String]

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
        var formats = Set<String>()
        for index in 0..<count {
            let offset = index * Self.blockSize
            let block = bytes[offset..<(offset + Self.blockSize)]
            if block.reduce(UInt8(0), &+) != 0 {
                warnings.append("第 \(index + 1) 块的校验和错误。")
            }
            if index > 0, block.first == 0x02 {
                if let transfer = Self.hdrTransferFunctions(Array(block)) {
                    formats.formUnion(transfer)
                } else {
                    warnings.append("第 \(index + 1) 块的 CTA 数据长度超出范围。")
                }
            }
        }
        hdrFormats = formats.sorted()
        problems = warnings
        let descriptors = stride(from: 54, to: 126, by: 18).map { Array(bytes[$0..<($0 + 18)]) }
        name = descriptors.compactMap(Self.displayName).first
        firstTiming = descriptors.compactMap(Self.timing).first
    }

    // MARK: - 报告

    var fields: [(String, String)] {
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
        let bytes = descriptor.dropFirst(5).prefix { (32...126).contains($0) }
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

    // MARK: - CTA 扩展

    private static func hdrTransferFunctions(_ block: [UInt8]) -> [String]? {
        let end = Int(block[2])
        guard end != 0, block[1] >= 3 else { return [] }
        guard (4...127).contains(end) else { return nil }
        var offset = 4
        var result = [String]()
        while offset < end {
            let tag = block[offset] >> 5
            let length = Int(block[offset] & 31)
            let next = offset + 1 + length
            guard next <= end else { return nil }
            if tag == 7, length >= 3, block[offset + 1] == 6 {
                let flags = block[offset + 2]
                if flags & 0x02 != 0 { result.append("传统 HDR") }
                if flags & 0x04 != 0 { result.append("PQ") }
                if flags & 0x08 != 0 { result.append("HLG") }
            }
            offset = next
        }
        return result
    }
}
