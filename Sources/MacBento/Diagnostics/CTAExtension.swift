/**
 * [INPUT]: 接收 EDIDRecord 切出的单个 128 字节 CTA 扩展。
 * [OUTPUT]: CTAExtension 解析音频、颜色、HDR、详细时序和 HDMI 声明。保留每个 HDMI 厂商块的物理地址。
 * [POS]: Diagnostics 的 CTA 边界。整块长度通过检查后才交付结果，避免读到下一段时序。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct CTAExtension {
    private(set) var hdrFormats: [String] = []
    private(set) var hdmiAddresses: [UInt16] = []
    private(set) var fields: [(String, String)] = []
    private(set) var descriptors: [[UInt8]] = []

    init?(_ block: [UInt8]) {
        guard block.count == 128, block[0] == 2 else { return nil }
        let end = Int(block[2])
        fields.append(("版本", String(block[1])))
        if block[1] >= 2 {
            if block[3] & 0x40 != 0 { fields.append(("基本音频", "支持")) }
            let formats = Self.bits(block[3] >> 4, ["YCbCr 4:2:2", "YCbCr 4:4:4"])
            append("色度采样", formats)
        }
        guard end != 0 else { return }
        guard (4...127).contains(end) else { return nil }
        for start in stride(from: end, through: 127 - 18, by: 18) {
            let bytes = Array(block[start..<(start + 18)])
            if bytes[0] == 0, bytes[1] == 0 { break }
            descriptors.append(bytes)
        }
        guard block[1] >= 3 else { return }
        var offset = 4
        while offset < end {
            let tag = block[offset] >> 5
            let next = offset + 1 + Int(block[offset] & 31)
            guard next <= end else { return nil }
            let bytes = Array(block[(offset + 1)..<next])
            switch tag {
            case 1:
                guard bytes.count.isMultiple(of: 3) else { return nil }
                for i in stride(from: 0, to: bytes.count, by: 3) {
                    audio(bytes[i], bytes[i + 1], bytes[i + 2])
                }
            case 3:
                // HDMI 厂商块中的两字节物理地址不可缺失。短块不能被另一个地址掩盖。
                guard !bytes.starts(with: [0x03, 0x0c, 0x00]) || bytes.count >= 5 else { return nil }
                vendor(bytes)
            case 7:
                guard let extended = bytes.first else { return nil }
                switch extended {
                case 5:
                    guard bytes.count >= 3 else { return nil }
                    colorimetry(bytes)
                case 6:
                    guard bytes.count >= 3 else { return nil }
                    hdr(bytes)
                case 14 where bytes.count > 1:
                    append("仅 4:2:0 的视频编号", bytes.dropFirst().map { String($0) })
                default: break
                }
            default: break
            }
            offset = next
        }
    }

    private static func bits(_ value: UInt8, _ labels: [String]) -> [String] {
        labels.enumerated().compactMap { index, label in value & (1 << index) != 0 ? label : nil }
    }

    private mutating func append(_ label: String, _ values: [String]) {
        guard !values.isEmpty else { return }
        fields.append((label, values.joined(separator: "、")))
    }

    // MARK: - 音频与接口

    private mutating func audio(_ format: UInt8, _ frequencies: UInt8, _ extra: UInt8) {
        let code = Int((format >> 3) & 15)
        let names = ["", "LPCM", "AC-3", "MPEG-1", "MP3", "MPEG-2", "AAC LC", "DTS",
                     "ATRAC", "DSD", "E-AC-3", "DTS-HD", "MAT", "DST", "WMA Pro"]
        guard code != 0 else { return }
        guard code < names.count else {
            fields.append(("扩展音频编号", String(extra >> 3)))
            return
        }
        var details = [names[code], "最多 \((format & 7) + 1) 声道"]
        let rates = Self.bits(frequencies, ["32", "44.1", "48", "88.2", "96", "176.4", "192"])
        if !rates.isEmpty { details.append(rates.joined(separator: "/") + " kHz") }
        if code == 1 {
            let depths = Self.bits(extra, ["16", "20", "24"])
            if !depths.isEmpty { details.append(depths.joined(separator: "/") + " 位") }
        } else if (2...8).contains(code), extra > 0 {
            details.append("最高 \(Int(extra) * 8) kbps")
        }
        fields.append(("音频格式", details.joined(separator: " · ")))
    }

    private mutating func vendor(_ bytes: [UInt8]) {
        if bytes.starts(with: [0x03, 0x0c, 0x00]), bytes.count >= 5 {
            fields.append(("厂商数据块", "HDMI"))
            hdmiAddresses.append(UInt16(bytes[3]) << 8 | UInt16(bytes[4]))
            if bytes.count > 5 {
                append("HDMI 深色", Self.bits(bytes[5] >> 4, ["10 位", "12 位", "16 位"]))
            }
            if bytes.count > 6, bytes[6] > 0 {
                fields.append(("最高 TMDS 时钟", "\(Int(bytes[6]) * 5) MHz"))
            }
        } else if bytes.starts(with: [0xd8, 0x5d, 0xc4]), bytes.count >= 7 {
            fields.append(("厂商数据块", "HDMI Forum"))
            if bytes[4] > 0 {
                fields.append(("最高 TMDS 字符率", "\(Int(bytes[4]) * 5) 百万字符/秒"))
            }
        }
    }

    // MARK: - 色彩与 HDR

    private mutating func colorimetry(_ bytes: [UInt8]) {
        let spaces = Self.bits(bytes[1], ["xvYCC 601", "xvYCC 709", "sYCC 601", "opYCC 601",
                                         "opRGB", "BT.2020 cYCC", "BT.2020 YCC", "BT.2020 RGB"])
        append("色彩编码", spaces + Self.bits(bytes[2] >> 6, ["ICtCp", "ST 2113 RGB (P3)"]))
    }

    private mutating func hdr(_ bytes: [UInt8]) {
        hdrFormats += Self.bits(bytes[1] >> 1, ["传统 HDR", "PQ", "HLG"])
        if bytes[2] & 1 != 0 { fields.append(("HDR 静态元数据", "类型 1")) }
        // CTA-861 给出内容亮度目标，不能当作屏幕实测亮度。零值表示未提供。
        func luminance(_ index: Int) -> Double? {
            guard bytes.indices.contains(index), bytes[index] != 0 else { return nil }
            return 50 * pow(2, Double(bytes[index]) / 32)
        }
        if let maximum = luminance(3) {
            fields.append(("期望内容峰值", String(format: "%.1f cd/m²", maximum)))
            if bytes.count > 5, bytes[5] > 0 {
                let minimum = maximum * pow(Double(bytes[5]) / 255, 2) / 100
                fields.append(("期望内容最低亮度", String(format: "%.4f cd/m²", minimum)))
            }
        }
        if let average = luminance(4) {
            fields.append(("期望帧平均亮度上限", String(format: "%.1f cd/m²", average)))
        }
    }
}
