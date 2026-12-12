/**
 * [INPUT]: 依赖显示器返回的 DDC/CI 原始报文。
 * [OUTPUT]: 提供 DDCFeature、DDCReading 和 DDC 数据报编解码。
 * [POS]: Hardware 的协议边界。总线层只收发字节，界面只消费校验过的读数。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

enum DDCFeature: UInt8, CaseIterable {
    case brightness = 0x10
    case contrast = 0x12
    case volume = 0x62
    case mute = 0x8D
    case input = 0x60
}

struct DDCReading: Equatable {
    let current: UInt16
    let maximum: UInt16

    var fraction: Double? {
        guard maximum > 0, current <= maximum else { return nil }
        return Double(current) / Double(maximum)
    }

    func scaled(to fraction: Double) throws -> UInt16 {
        guard maximum > 0, (0...1).contains(fraction) else { throw HardwareError.range }
        return UInt16((Double(maximum) * fraction).rounded())
    }
}

enum HardwareError: LocalizedError {
    case noDevice, ambiguous, unavailable, noReply, unsupported, range, writeFailed

    var errorDescription: String? {
        switch self {
        case .noDevice: return "目标显示器已断开。"
        case .ambiguous: return "无法区分同型号显示器。请暂时断开另一台。"
        case .unavailable: return "无法访问此屏幕的硬件控制通道。请检查连接线或转接器。"
        case .noReply: return "没有收到有效答复。请在显示器菜单中开启 DDC/CI 后重试。"
        case .unsupported: return "显示器未报告这项控制。"
        case .range: return "设置值超出了显示器的有效范围。"
        case .writeFailed: return "显示器未接受新设置。请刷新后重试。"
        }
    }
}

enum DDC {
    // --- DDC/CI 的首字节由控制器发送，校验时仍须计入。 ---
    static let target: UInt8 = 0x6E
    static let host: UInt8 = 0x51
    static let replySize = 11

    static func request(_ feature: DDCFeature, value: UInt16? = nil) -> [UInt8] {
        var bytes: [UInt8]
        if let value {
            bytes = [0x84, 0x03, feature.rawValue, UInt8(value >> 8), UInt8(truncatingIfNeeded: value)]
        } else {
            bytes = [0x82, 0x01, feature.rawValue]
        }
        bytes.append(bytes.reduce(target ^ host, ^))
        return bytes
    }

    static func decode(_ bytes: [UInt8], for feature: DDCFeature) throws -> DDCReading {
        guard bytes.count == replySize, bytes[0] == target, bytes[1] == 0x88,
              bytes[2] == 0x02, bytes[4] == feature.rawValue,
              bytes.reduce(UInt8(0x50), ^) == 0 else { throw HardwareError.noReply }
        guard bytes[3] == 0 else { throw HardwareError.unsupported }
        let reading = DDCReading(current: UInt16(bytes[8]) << 8 | UInt16(bytes[9]),
                                 maximum: UInt16(bytes[6]) << 8 | UInt16(bytes[7]))
        switch feature {
        case .brightness, .contrast, .volume:
            guard reading.fraction != nil else { throw HardwareError.unsupported }
        case .mute:
            guard [1, 2].contains(reading.current) else { throw HardwareError.unsupported }
        case .input:
            guard reading.current != 0 else { throw HardwareError.unsupported }
        }
        return reading
    }
}
