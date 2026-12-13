/**
 * [INPUT]: SkyLight 以四个 32 位字描述一个输出格式。DisplaySignal 提供同一时序下驱动认可的 IOAV 色彩。
 * [OUTPUT]: SignalLink 读取真实选中行。SignalMode 将两套编号归一。SignalChange 判断试用、确认和还原。
 * [POS]: 外屏传输色彩的纯值规则。桌面、链路与接线身份由 SignalTarget 独立核对。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct SignalMode: Hashable, Sendable {
    let depth, range, transfer, encoding: UInt32

    // MARK: - IOAV 与 SkyLight 的全范围标志相反。4:4:4 和 4:2:0 的编号也相反。
    static func ioAV(depth: Int, levels: Int, transfer: Int, encoding: Int) -> Self? {
        guard let bits = UInt32(exactly: depth), let curve = UInt32(exactly: transfer),
              (0...1).contains(levels), (0...3).contains(encoding) else { return nil }
        let result = Self(depth: bits, range: UInt32(1 - levels), transfer: curve,
                          encoding: [0, 3, 2, 1][encoding])
        return result.known ? result : nil
    }

    var known: Bool { [8, 10, 12, 16].contains(depth) && range <= 1 && transfer <= 3 && encoding <= 3 }
    var low: UInt64 { UInt64(depth) | (UInt64(range) << 32) }
    var high: UInt64 { UInt64(transfer) | (UInt64(encoding) << 32) }

    var title: String {
        guard known else { return "系统未识别的格式" }
        let codec = ["RGB 4:4:4", "YCbCr 4:4:4", "YCbCr 4:2:2", "YCbCr 4:2:0"][Int(encoding)]
        let curve = ["SDR", "HDR 伽马", "HDR PQ", "HDR HLG"][Int(transfer)]
        return "\(codec) · \(depth) 位 · \(range == 1 ? "全范围" : "有限范围") · \(curve)"
    }
}

struct SignalLink: Equatable, Sendable {
    static let capacity: Int32 = 4096
    let mode: Int32
    let formats: [SignalMode]
    let active: SignalMode

    init?(mode: Int32, formats: [SignalMode], selected: Int32) {
        guard mode >= 0, formats.indices.contains(Int(selected)) else { return nil }
        self.mode = mode
        active = formats[Int(selected)]
        var seen = Set<SignalMode>()
        self.formats = formats.filter { seen.insert($0).inserted }
    }

    static func decode(mode: Int32, words: [UInt32], count: Int32, selected: Int32) -> Self? {
        guard (1...capacity).contains(count), Int(count) <= words.count / 4 else { return nil }
        return Self(mode: mode, formats: (0..<Int(count)).map {
            let i = 4 * $0
            return SignalMode(depth: words[i], range: words[i + 1], transfer: words[i + 2], encoding: words[i + 3])
        }, selected: selected)
    }

    func choices(allowed: Set<SignalMode>) -> [SignalMode] {
        guard active.known, allowed.contains(active) else { return [] }
        return formats.filter { $0.known && $0 != active && $0.transfer == active.transfer && allowed.contains($0) }
    }
}

struct SignalChange {
    enum Step: Equatable { case wait, offer, revert, restored, failed, conflict }
    let before: SignalLink
    let proposed: SignalMode
    private var matched = false
    private var cancelling: Duration?
    private var restoring: Duration?
    private static let settle = Duration.seconds(5)

    init?(before: SignalLink, proposed: SignalMode) {
        guard before.active.known, proposed.known, before.active != proposed,
              proposed.transfer == before.active.transfer, before.formats.contains(proposed) else { return nil }
        self.before = before
        self.proposed = proposed
    }

    // 每次写入都要重新核对目标、现值与原值。只撤销本次试用写入的格式。
    func canWrite(_ value: SignalMode, on current: SignalLink, allowed: Set<SignalMode>) -> Bool {
        guard current.mode == before.mode, current.choices(allowed: allowed).contains(value) else { return false }
        return (value == proposed && current.active == before.active)
            || (value == before.active && current.active == proposed)
    }

    mutating func inspect(_ status: SignalLink?, elapsed: Duration, cancel: Bool = false) -> Step {
        guard elapsed >= .zero else { return .failed }
        if let status, status.mode != before.mode ||
            (status.active != proposed && status.active != before.active) { return .conflict }

        if let restoring {
            if status?.active == before.active, matched { return .restored }
            matched = status?.active == before.active
            return elapsed - restoring >= Self.settle ? .failed : .wait
        }

        // 驱动会延迟切换。若用户在读回前撤销，继续观察到初始切换期结束。
        if cancelling == nil && (cancel || elapsed >= .seconds(DisplayPreview.timeout) ||
                                 (elapsed >= Self.settle && status?.active != proposed)) {
            cancelling = elapsed
        }
        if let cancelling {
            matched = false
            if status?.active == proposed {
                restoring = elapsed
                return .revert
            }
            if status?.active == before.active && elapsed >= Self.settle { return .restored }
            return elapsed - cancelling >= Self.settle ? .failed : .wait
        }
        let previous = matched
        matched = status?.active == proposed
        return previous && matched ? .offer : .wait
    }
}
