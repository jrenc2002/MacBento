/**
 * [INPUT]: 命令行或快捷指令只传入 HDR 开关或旋转角度。ModeRecovery 校验唯一桌面。AdvancedDisplayAPI 读写原屏。
 * [OUTPUT]: DisplayAdjustment 按当前值计算目标。AdjustmentIO 连续核对两次，失败时仅在原屏且无第三方改值时尝试恢复。
 * [POS]: Advanced 的无窗口切换。DisplayTrial 保证同进程互斥。注入读写和等待后可离线验证。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

enum DisplayAdjustment: Equatable {
    case hdr(Bool)
    case rotation(Int32, offset: Bool)

    static let angles: [Int32] = [0, 90, 180, 270]

    static func valid(_ angle: Int32, offset: Bool) -> Bool {
        offset ? [-270, -180, -90, 90, 180, 270].contains(angle) : angles.contains(angle)
    }

    func values(in state: AdvancedCapabilities) throws -> (original: AdvancedSetting, requested: AdvancedSetting) {
        switch self {
        case .hdr(let enabled):
            guard state.canSetHDR, let old = state.hdr else { throw Issue.unavailable }
            return (.hdr(old), .hdr(enabled))
        case .rotation(let angle, let offset):
            guard state.canRotate, let old = state.angle, Self.angles.contains(old),
                  Self.valid(angle, offset: offset) else { throw Issue.unavailable }
            return (.rotation(old), .rotation(offset ? (old + angle + 360) % 360 : angle))
        }
    }

    enum Issue: String, LocalizedError {
        case unavailable = "屏幕不支持此设置或无法读取。Display control unavailable."
        case busy = "请先结束当前显示试用或切换。Another display change is in progress."
        case changed = "目标屏幕或设置已改变。Display or setting changed."
        case restored = "未确认切换，已复核原设置。Change unconfirmed. Original value verified."
        case unknown = "无法确认原设置，请检查显示器。Check the display. Restoration unconfirmed."
        var errorDescription: String? { rawValue }
    }
}

@MainActor
struct AdjustmentIO {
    typealias Issue = DisplayAdjustment.Issue
    let matches: () -> Bool
    let read: (AdvancedSetting) -> AdvancedSetting?
    let write: (AdvancedSetting) throws -> Void
    let wait: () async throws -> Void

    static func system(_ screen: DisplayInfo) -> Self {
        let target = DisplayEndpoint(id: screen.id, uuid: screen.uuid, name: screen.name)
        return Self(matches: {
            let screens = DisplayCatalog.screens(includeModes: false)
            guard let fresh = screens.first(where: { $0.id == target.id && $0.uuid == target.uuid }) else { return false }
            return ModeRecovery.canApply(fresh, among: screens)
        }, read: {
            AdvancedDisplayAPI.current($0, on: target)
        }, write: {
            try AdvancedDisplayAPI.applyExact($0, to: target)
        }, wait: {
            try await Task.sleep(for: .milliseconds(200))
        })
    }

    func apply(_ adjustment: DisplayAdjustment, state: AdvancedCapabilities) async throws -> AdvancedSetting {
        try Task.checkCancellation()
        let (old, next) = try adjustment.values(in: state)
        guard matches(), read(old) == old else { throw Issue.changed }
        guard next != old else { return old }
        try write(next)
        do {
            if try await confirmed(next, allowing: old) { return next }
        } catch Issue.changed {
            throw Issue.changed
        } catch {
            try await restore(old, replacing: next)
            throw error
        }
        try await restore(old, replacing: next)
        throw Issue.restored
    }

    // MARK: - 等待异步切换。读数缺失时重新计数。换屏或第三个值立即结束。
    private func confirmed(_ goal: AdvancedSetting, allowing previous: AdvancedSetting) async throws -> Bool {
        var seen = false
        for _ in 0..<20 {
            try await wait()
            try Task.checkCancellation()
            guard matches() else { throw Issue.changed }
            let value = read(goal)
            guard value == nil || value == previous || value == goal else { throw Issue.changed }
            if value == goal && seen { return true }
            seen = value == goal
        }
        return false
    }

    // 取消后仍需复核恢复。独立任务只负责同一目标的还原，并由调用者等待结束。
    private func restore(_ old: AdvancedSetting, replacing next: AdvancedSetting) async throws {
        try await Task { @MainActor in
            guard matches() else { throw Issue.changed }
            guard let current = read(old) else { throw Issue.unknown }
            guard current == old || current == next else { throw Issue.changed }
            do {
                try write(old)
                guard try await confirmed(old, allowing: next) else { throw Issue.unknown }
            } catch {
                throw Issue.unknown
            }
        }.value
    }
}
