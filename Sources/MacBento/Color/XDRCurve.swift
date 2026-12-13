/**
 * [INPUT]: ToneCurve 提供普通色表，试用会话传入已核实的屏幕身份、系统余量和连续计时。
 * [OUTPUT]: XDRCurve 只为接近原始状态的单调色表计算扩展值。XDRChange 核对写入并按所有权撤销。
 * [POS]: 独立于常规调色。只有试用路径允许值高于 1，预设、分组和快捷键均不能写入扩展色表。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

enum XDRIssue: String, LocalizedError {
    case unavailable = "仅支持已识别的 Apple 芯片内建 XDR 屏。请先打开屏盖并退出镜像。"
    case occupied = "请先结束其他显示试用，恢复原厂色彩配置、默认调色和 100% 软件亮度。"
    case power = "电量不足、处于低电量模式或系统温度较高时无法继续试用。"
    case changed = "屏幕状态已变化，试用已停止。"
    case curve = "无法取得可恢复的标准色表。请检查色彩配置和其他调色工具。"
    case headroom = "可用 HDR 余量不足，请降低倍数后重试。"
    case rejected = "系统未确认扩展色表。"
    case expired = "试用结束。"
    case conflict = "色表已被更改，未覆盖新设置。请在系统设置中检查显示器颜色。"
    case restore = "未确认色表还原。请退出应用并在系统设置中检查显示器颜色。"
    var errorDescription: String? { rawValue }
}

struct XDRCurve {
    static let limits = 1.05...1.50
    let gain: Double
    let original: ToneCurve
    let expanded: ToneCurve

    init(original: ToneCurve, gain: Double) throws {
        guard Self.limits.contains(gain) else { throw XDRIssue.headroom }
        guard original.isUsable, original.red.count >= 16,
              [original.red, original.green, original.blue].allSatisfy(Self.standard) else {
            throw XDRIssue.curve
        }
        self.gain = gain
        self.original = original
        func scale(_ samples: [Float]) -> [Float] { samples.map { $0 * Float(gain) } }
        expanded = ToneCurve(red: scale(original.red), green: scale(original.green), blue: scale(original.blue))
    }

    // MARK: - 排除非单调、黑位偏高和已经明显调整过的色表。
    private static func standard(_ values: [Float]) -> Bool {
        guard let first = values.first, let last = values.last, first <= 0.01, last >= 0.99 else { return false }
        for i in values.indices {
            if i > 0 && values[i] < values[i - 1] { return false }
            if abs(values[i] - Float(i) / Float(values.count - 1)) > 0.08 { return false }
        }
        return true
    }

    // 允许系统对采样值量化。若系统把高光截断到 1，仍须撤回对中间调的修改。
    static func matches(_ actual: ToneCurve, _ expected: ToneCurve, clipped: Bool = false) -> Bool {
        func near(_ a: [Float], _ b: [Float]) -> Bool {
            a.count == b.count && zip(a, b).allSatisfy { abs($0 - (clipped ? min(1, $1) : $1)) <= 0.001 }
        }
        return near(actual.red, expected.red) && near(actual.green, expected.green) && near(actual.blue, expected.blue)
    }
}

@MainActor
struct XDRChange {
    static let duration = 15
    static let warmup = Duration.seconds(5)

    let curve: XDRCurve
    let samePanel: () -> Bool
    let read: () -> ToneCurve?
    let write: (ToneCurve) -> Bool
    private(set) var wrote = false
    private var ready = false

    init(curve: XDRCurve, samePanel: @escaping () -> Bool, read: @escaping () -> ToneCurve?,
         write: @escaping (ToneCurve) -> Bool) {
        self.curve = curve
        self.samePanel = samePanel
        self.read = read
        self.write = write
    }

    // MARK: - 亮点只让系统提供余量。连续两次满足所选倍数后，才放大整个显示器的三通道色表。
    mutating func sample(headroom: Double, elapsed: Duration) throws {
        guard elapsed >= .zero, elapsed < .seconds(Self.duration) else { throw XDRIssue.expired }
        guard samePanel() else { throw XDRIssue.changed }
        guard headroom.isFinite, headroom >= 1 else { throw XDRIssue.headroom }
        if wrote {
            guard headroom >= curve.gain else { throw XDRIssue.headroom }
            guard let actual = read(), XDRCurve.matches(actual, curve.expanded) else { throw XDRIssue.conflict }
            return
        }
        guard elapsed < Self.warmup else { throw XDRIssue.headroom }
        guard headroom >= curve.gain else { ready = false; return }
        guard ready else { ready = true; return }
        guard let actual = read(), XDRCurve.matches(actual, curve.original), samePanel() else {
            throw XDRIssue.conflict
        }
        wrote = true
        guard write(curve.expanded), samePanel(), let result = read(), XDRCurve.matches(result, curve.expanded)
        else { throw XDRIssue.rejected }
    }

    // MARK: - 读回优先。系统或其他程序已经接管时，不向未知目标或新色表写入。
    mutating func restore() throws {
        guard wrote else { return }
        guard samePanel(), let current = read() else { throw XDRIssue.restore }
        if XDRCurve.matches(current, curve.original) { wrote = false; return }
        guard XDRCurve.matches(current, curve.expanded) || XDRCurve.matches(current, curve.expanded, clipped: true)
        else { throw XDRIssue.conflict }
        guard samePanel(), write(curve.original), samePanel(),
              let restored = read(), XDRCurve.matches(restored, curve.original) else { throw XDRIssue.restore }
        wrote = false
    }
}
