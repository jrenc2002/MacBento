/**
 * [INPUT]: MonitorConnection 提供同一通道的读写。DisplayHardware 在队列内核对屏幕身份。
 * [OUTPUT]: MonitorAudio 按原始量程调节音量或切换静音，只返回显示器复核后的读数。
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
    private func target(from reading: DDCReading) throws -> UInt16 {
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
        guard current() else { throw HardwareError.noDevice }
        let before = try read()
        let next = try target(from: before)
        guard current() else { throw HardwareError.noDevice }
        guard next != before.current else { return before }
        try write(next)
        guard current() else { throw HardwareError.noDevice }
        let result = try read()
        guard current() else { throw HardwareError.noDevice }
        guard result.current == next, feature != .volume || result.maximum == before.maximum else {
            throw HardwareError.writeFailed
        }
        return result
    }
}
