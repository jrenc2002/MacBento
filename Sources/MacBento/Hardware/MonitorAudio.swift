/**
 * [INPUT]: MonitorConnection 提供同一通道的读写。DisplayHardware 在队列内核对屏幕身份。
 * [OUTPUT]: MonitorAudio 保留逐次按键顺序。MonitorCommand 为按键和快捷指令复用单项读取、限幅和读回。
 * [POS]: 一次操作只访问一个控制码。读写期间换屏、读数无效、量程改变或写入未生效都中止。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

enum MonitorAudio: Equatable {
    case volume([Double])
    case toggleMute

    var feature: DDCFeature {
        switch self {
        case .volume: .volume
        case .toggleMute: .mute
        }
    }

    // MARK: - 每一步都限幅，触顶后反向按键立即生效。只在发给硬件前取整一次。
    fileprivate func target(from reading: DDCReading) throws -> UInt16 {
        switch self {
        case let .volume(steps):
            guard let start = reading.fraction else { throw HardwareError.unsupported }
            let end = try steps.reduce(start) { value, step in
                guard (-1...1).contains(step) else { throw HardwareError.range }
                return min(1, max(0, value + step))
            }
            return try reading.scaled(to: end)
        case .toggleMute:
            guard reading.current == 1 || reading.current == 2 else { throw HardwareError.unsupported }
            return reading.current == 1 ? 2 : 1
        }
    }

    func apply(current: () -> Bool, read: () throws -> DDCReading,
               write: (UInt16) throws -> Void) throws -> DDCReading {
        try MonitorCommand.audio(self).apply(current: current, read: read, write: write)
    }
}

// MARK: - 未指定值时只读。按键使用相对增量，自动化使用绝对百分比。
enum MonitorCommand {
    case audio(MonitorAudio)
    case volume(Double?)
    case contrast(Double?)
    case mute(Bool?)

    var feature: DDCFeature {
        switch self {
        case .audio(let key): key.feature
        case .volume: .volume
        case .contrast: .contrast
        case .mute: .mute
        }
    }

    private func target(from reading: DDCReading) throws -> UInt16 {
        switch self {
        case .audio(let key):
            return try key.target(from: reading)
        case .mute(let muted):
            guard reading.current == 1 || reading.current == 2 else { throw HardwareError.unsupported }
            guard let muted else { return reading.current }
            return muted ? 1 : 2
        case .volume(let percent), .contrast(let percent):
            guard reading.fraction != nil else { throw HardwareError.unsupported }
            guard let percent else { return reading.current }
            return try reading.scaled(to: percent / 100)
        }
    }

    func apply(current: () -> Bool, read: () throws -> DDCReading,
               write: (UInt16) throws -> Void) throws -> DDCReading {
        guard current() else { throw HardwareError.noDevice }
        let before = try read()
        let next = try target(from: before)
        guard current() else { throw HardwareError.noDevice }
        guard next != before.current else { return before }
        try write(next)
        guard current() else { throw HardwareError.noDevice }
        let result = try read()
        guard current() else { throw HardwareError.noDevice }
        guard result.current == next, !feature.isContinuous || result.maximum == before.maximum else {
            throw HardwareError.writeFailed
        }
        return result
    }
}
