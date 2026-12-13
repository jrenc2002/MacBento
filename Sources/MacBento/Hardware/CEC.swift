/**
 * [INPUT]: EDIDRecord 给出 HDMI 物理地址。CECChannel 提供限于 CEC 的通道读数与发送步骤。
 * [OUTPUT]: CECConnection 绑定屏幕与端口并提供直连设备摘要。CECCommand 支持电视音量、输入和定向电源请求。
 * [POS]: Hardware 的 CEC 协议边界。每帧重核路径。区分通道发送结果和电视实际状态。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics
import CryptoKit
import Foundation

enum CECError: String, LocalizedError {
    case platform = "HDMI-CEC 控制仅适用于 Apple 芯片原生版本。"
    case interface = "当前系统缺少 HDMI-CEC 通道接口。"
    case display = "需要已唤醒的外接实体显示器。"
    case path = "无法核实 HDMI 连接。请检查设备和转接器。"
    case ambiguous = "无法将 CEC 通道与屏幕一一对应。请仅连接一台外接屏。"
    case edid = "屏幕识别数据未通过校验。"
    case address = "未找到唯一有效的 HDMI 物理地址。"
    case unsupported = "未检测到支持 CEC 的 HDMI 通道。"
    case inactive = "CEC 通道未启动。请检查电视的 HDMI-CEC 设置。"
    case source = "系统没有分配唯一的 CEC 播放设备地址。"
    case changed = "HDMI 连接已变化。请重新检测。"
    case input = "HDMI 输入编号须在 1 至 15 之间。"
    case read = "无法读取 CEC 通道状态。"
    case write = "系统未确认 CEC 写入。请核对电视状态。"
    case busy = "CEC 通道忙。请稍后再试。"
    case rejected = "CEC 通道报告传输错误或设备未应答。"
    case timeout = "未收到 CEC 发送结果。请核对电视状态。"
    case release = "未确认遥控键已松开。请检查电视音量。"
    case power = "电视电源需要一台直连、已唤醒且独立显示的外接屏。"
    case expired = "本次待机发送窗口已结束，未继续发送。"

    var errorDescription: String? { rawValue }
}

enum CECCommand: Equatable, Sendable {
    case volumeUp, volumeDown, toggleMute, hdmi(Int)
    case power(CECPower)
}

// MARK: - 地址与连接

struct CECConnection: Equatable, Sendable {
    let displayID: CGDirectDisplayID
    let uuid: String
    let logicalAddress: UInt8
    private let avID, dpID: UInt64
    private let edid: Data
    private let physical: UInt16

    var addressText: String {
        [12, 8, 4, 0].map { String(physical >> $0 & 15, radix: 16, uppercase: true) }
            .joined(separator: ".")
    }

    // 地址有多层时可能还经过功放或切换器，不能认定 Mac 直连某个电视接口。
    var input: Int? { physical & 0x0fff == 0 ? Int(physical >> 12) : nil }

    // EDID 含 HDMI 物理路径。只在用户选择电源联动后保存其摘要。
    var powerTarget: CECPowerTarget? {
        guard input != nil else { return nil }
        return CECPowerTarget(uuid: uuid, digest: Data(SHA256.hash(data: edid)))
    }

    init(displayID: CGDirectDisplayID, uuid: String, avID: UInt64, dpID: UInt64,
         edid: Data, channel: any CECChannel) throws {
        guard avID != 0, dpID != 0, !uuid.isEmpty else { throw CECError.path }
        guard let record = try? EDIDRecord(edid), record.problems.isEmpty else { throw CECError.edid }
        guard record.hdmiAddresses.count == 1, let physical = record.hdmiAddresses.first,
              physical != .max, physical != 0 else { throw CECError.address }
        // 第一个零之后的每一层都必须为零。
        for shift in [12, 8, 4] where physical >> shift & 15 == 0 {
            guard physical & ((1 << shift) - 1) == 0 else { throw CECError.address }
        }
        self.displayID = displayID
        self.uuid = uuid
        self.avID = avID
        self.dpID = dpID
        self.edid = edid
        self.physical = physical
        logicalAddress = try Self.playbackAddress(channel)
    }

    private static func playbackAddress(_ channel: any CECChannel) throws -> UInt8 {
        guard try channel.read(.capability) & 1 != 0 else { throw CECError.unsupported }
        guard try channel.read(.control) & 1 != 0 else { throw CECError.inactive }
        let mask = try channel.read(.logicalMask)
        let addresses = [UInt8(4), 8, 11].filter { mask & (1 << $0) != 0 }
        guard addresses.count == 1, let source = addresses.first else { throw CECError.source }
        return source
    }
}

// MARK: - 传输接口没有任意字节或任意寄存器的写入口

enum CECRegister: UInt32 {
    case capability = 0x3000
    case control = 0x3001
    case transmit = 0x3003
    case flags = 0x3004
    case logicalMask = 0x300e
}

struct CECFrame: Equatable {
    let bytes: [UInt8]

    private init(_ bytes: [UInt8]) { self.bytes = bytes }

    static func sequence(_ command: CECCommand, from source: UInt8) throws -> [Self] {
        guard [4, 8, 11].contains(source) else { throw CECError.source }
        let tv = source << 4
        let key: UInt8
        switch command {
        case .volumeUp: key = 0x41
        case .volumeDown: key = 0x42
        case .toggleMute: key = 0x43
        case .power(let action):
            // Image View On 与 Standby 仅投递到电视逻辑地址 0。禁用广播，避免联动功放。
            return [Self([tv, action.rawValue])]
        case .hdmi(let index):
            guard (1...15).contains(index) else { throw CECError.input }
            // Set Stream Path 使用广播地址和电视的一级物理路径。不发送唤醒指令。
            return [Self([tv | 15, 0x86, UInt8(index) << 4, 0])]
        }
        return [Self([tv, 0x44, key]), Self([tv, 0x45])]
    }
}

enum CECTransfer: Equatable {
    case clearTransmitFlags
    case stage(CECFrame)
    case send(CECFrame)

    var address: UInt32 {
        switch self {
        case .clearTransmitFlags: CECRegister.flags.rawValue
        case .stage: 0x3020
        case .send: CECRegister.transmit.rawValue
        }
    }

    var bytes: [UInt8] {
        switch self {
        case .clearTransmitFlags: [0xf0] // 只清发送标志。接收标志留给系统。
        case .stage(let frame): frame.bytes
        case .send(let frame): [0x80 | UInt8(frame.bytes.count - 1)]
        }
    }
}

protocol CECChannel {
    func read(_ register: CECRegister) throws -> UInt16
    func write(_ step: CECTransfer) throws
    func wait()
}

// MARK: - 每条指令独占硬件队列。遥控键必须在同一路径上松开。

extension CECConnection {
    func send(_ command: CECCommand, via channel: any CECChannel,
              beforePowerTrigger: () throws -> Void = {},
              recheck: () throws -> CECConnection) throws {
        let frames = try CECFrame.sequence(command, from: logicalAddress)
        var attempted = false
        func checkPath() throws {
            guard try recheck() == self, try Self.playbackAddress(channel) == logicalAddress else {
                throw CECError.changed
            }
        }
        func submit(_ frame: CECFrame) throws {
            for _ in 0..<100 {
                if try channel.read(.transmit) & 0x80 == 0 { break }
                channel.wait()
            }
            try checkPath()
            guard try channel.read(.transmit) & 0x80 == 0 else { throw CECError.busy }
            if try channel.read(.flags) & 0xf0 != 0 {
                try channel.write(.clearTransmitFlags)
                guard try channel.read(.flags) & 0xf0 == 0 else { throw CECError.busy }
            }
            try channel.write(.stage(frame))
            try checkPath()
            guard try channel.read(.transmit) & 0x80 == 0,
                  try channel.read(.flags) & 0xf0 == 0 else { throw CECError.busy }
            // 通道读取期间 Mac 可挂起。触发前复核期限，避免唤醒后补发过期待机。
            if case .power = command { try beforePowerTrigger() }
            attempted = true
            try channel.write(.send(frame))
            for _ in 0..<150 {
                let flags = try channel.read(.flags)
                if flags & 0xe0 != 0 { throw CECError.rejected }
                if flags & 0x10 != 0 { return }
                channel.wait()
            }
            throw CECError.timeout
        }
        guard let first = frames.first else { return }
        let result = Result { try submit(first) }
        // 即使按下超时，电视也可能收到了按键。只补松开，不重放按下。
        if attempted, frames.count == 2 {
            do { try submit(frames[1]) }
            catch { throw CECError.release }
        }
        try result.get()
    }
}
