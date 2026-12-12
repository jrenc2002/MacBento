/**
 * [INPUT]: 从 AdvancedDisplayAPI 读取系统记录，从 DisplayHardware 读取显示通道，前后核对设备身份。
 * [OUTPUT]: EDIDReadings 保留两个来源的独立结果，给出逐字节比对摘要。
 * [POS]: Diagnostics 的只读采集入口。不用系统缓存代替失败的硬件读取。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics
import Foundation

struct EDIDReadings {
    enum Source: String, CaseIterable {
        #if arch(arm64)
        case channel = "IOAV 显示通道"
        #else
        case channel = "IOKit 显示通道"
        #endif
        case system = "系统记录"
    }

    private let channel: Result<EDIDRecord, Error>
    private let system: Result<EDIDRecord, Error>

    private enum Issue: String, LocalizedError {
        case changed = "屏幕已断开或发生变化。请重新读取。"
        case absent = "系统没有返回识别数据。"
        case builtIn = "内建屏幕没有外接屏读取通道。"
        var errorDescription: String? { rawValue }
    }

    init(channel: Result<Data, Error>, system: Data?) {
        self.channel = channel.flatMap { bytes in Result { try EDIDRecord(bytes) } }
        self.system = Result {
            guard let system else { throw Issue.absent }
            return try EDIDRecord(system)
        }
    }

    subscript(_ source: Source) -> Result<EDIDRecord, Error> {
        source == .system ? system : channel
    }

    var preferred: Source {
        if case .success = system, case .failure = channel { return .system }
        return .channel
    }

    var comparison: String? {
        guard case let .success(a) = channel, case let .success(b) = system else { return nil }
        if a.data == b.data { return "显示通道与系统记录完全一致。" }
        let length = min(a.data.count, b.data.count)
        let changed = (0..<length).filter { a.data[$0] != b.data[$0] }
        let count = changed.count + abs(a.data.count - b.data.count)
        let first = String(format: "0x%04X", changed.first ?? length)
        return "共 \(count) 字节不同，首处偏移为 \(first)。"
    }

    @MainActor static func read(_ id: CGDirectDisplayID) async throws -> Self {
        guard DisplayCatalog.isOnline(id), let uuid = DisplayCatalog.identity(id) else { throw Issue.changed }
        let system = AdvancedDisplayAPI.systemEDID(id)
        let channel: Result<Data, Error>
        do {
            guard CGDisplayIsBuiltin(id) == 0 else { throw Issue.builtIn }
            channel = .success(try await DisplayHardware.edid(for: id))
        } catch {
            channel = .failure(error)
        }
        try Task.checkCancellation()
        guard DisplayCatalog.isOnline(id), DisplayCatalog.identity(id) == uuid else { throw Issue.changed }
        return Self(channel: channel, system: system)
    }
}
