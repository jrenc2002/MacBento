/**
 * [INPUT]: ModeRecovery 复核独立桌面，ScalingTarget 确认直连驱动。读取时复用本轮 DisplaySignal，写入时再查时序和候选。
 * [OUTPUT]: SignalTarget 读取系统当前格式和交集。每次切换前复核原屏、原时序与当前选中项。
 * [POS]: 外屏传输色彩的系统边界。仅对已验证调用约定的系统解析 SkyLight 接口。仅提交应用级配置。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit

// MARK: - macOS 27 arm64。结构按值传入，四个无符号字分装在两个整数寄存器。
@MainActor
private enum SignalAPI {
    private typealias Number = @convention(c) (UInt32, UnsafeMutablePointer<Int32>) -> Int32
    private typealias Count = @convention(c) (UInt32, Int32, UnsafeMutablePointer<Int32>) -> Int32
    private typealias Table = @convention(c) (
        UInt32, Int32, UnsafeMutableRawPointer, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>
    ) -> Int32
    private typealias Stage = @convention(c) (CGDisplayConfigRef, UInt32, UInt64, UInt64) -> Int32

    private static let handle: UnsafeMutableRawPointer? = {
        #if arch(arm64)
        guard ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 27 else { return nil }
        return dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LOCAL | RTLD_LAZY)
        #else
        return nil
        #endif
    }()

    private static func resolve<T>(_ key: String) -> T? {
        guard let handle, let entry = dlsym(handle, key) else { return nil }
        return unsafeBitCast(entry, to: T.self)
    }

    private static let number: Number? = resolve("SLSGetCurrentDisplayMode")
    private static let count: Count? = resolve("SLSGetDisplayOutputModeCount")
    private static let table: Table? = resolve("SLSGetDisplayOutputModeLinkDescriptions")
    private static let stage: Stage? = resolve("SLSConfigureDisplayOutputMode")

    static var readable: Bool { number != nil && count != nil && table != nil }
    static var writable: Bool { stage != nil }

    static func read(_ id: CGDirectDisplayID) -> SignalLink? {
        guard let number, let count, let table, CGDisplayIsOnline(id) == 1 else { return nil }
        var mode: Int32 = -1
        var total: Int32 = 0
        guard number(id, &mode) == 0, mode >= 0, count(id, mode, &total) == 0,
              (1...SignalLink.capacity).contains(total) else { return nil }
        // 两次读取间热插拔会改变条目数。预留完整上限，若计数或模式已变就丢弃本轮。
        var length = SignalLink.capacity
        var selection: Int32 = -1
        var words = [UInt32](repeating: 0, count: Int(length) * 4)
        let result = words.withUnsafeMutableBytes { raw -> Int32 in
            guard let base = raw.baseAddress else { return -1 }
            return table(id, mode, base, &length, &selection)
        }
        var after: Int32 = -1
        guard result == 0, length == total, number(id, &after) == 0, after == mode else { return nil }
        return SignalLink.decode(mode: mode, words: words, count: length, selected: selection)
    }

    static func submit(_ value: SignalMode, to id: CGDirectDisplayID, verify: () -> Bool) -> Bool {
        var config: CGDisplayConfigRef?
        guard let stage, CGBeginDisplayConfiguration(&config) == .success, let config else { return false }
        guard verify(), stage(config, id, value.low, value.high) == 0, verify() else {
            CGCancelDisplayConfiguration(config)
            return false
        }
        return CGCompleteDisplayConfiguration(config, .forAppOnly) == .success
    }
}

// MARK: - 锁定点选时的接线与桌面。拔插后不跟随新编号，也不向另一台同型号屏幕写入。
@MainActor
struct SignalTarget {
    let display: DisplayInfo
    private let path: String
    private let model: DisplayOverride
    private let timing: Int
    let link: SignalLink
    let options: [SignalMode]
    let reason: String?

    init(_ display: DisplayInfo, signal: DisplaySignal?, revision: Int) throws {
        guard SignalAPI.readable else {
            throw AdvancedDisplayError("读取传输色彩需要 Apple 芯片、macOS 27 和可用的系统接口。")
        }
        let screens = DisplayCatalog.screens(includeModes: false)
        guard !display.builtIn, ModeRecovery.canApply(display, among: screens),
              let model = ScalingTarget.connectedModel(display),
              let path = AdvancedDisplayAPI.signalPath(display.id) else {
            throw AdvancedDisplayError("仅支持已唤醒、独立显示的直连外屏。")
        }
        guard let reading = signal, reading.revision == revision, reading.path == path, let timing = reading.timingID,
              let link = SignalAPI.read(display.id),
              DisplayCatalog.identity(display.id) == display.uuid,
              AdvancedDisplayAPI.signalPath(display.id) == path else {
            throw AdvancedDisplayError("无法核实当前传输格式和原时序。请重新检测。")
        }
        self.display = display
        self.model = model
        self.path = path
        self.timing = timing
        self.link = link
        let available = Set(reading.candidates.compactMap(\.link))
        let choices = link.choices(allowed: available)
        if !SignalAPI.writable {
            reason = "系统未提供切换接口。"
        } else if !available.contains(link.active) {
            reason = "驱动未确认原格式可恢复。"
        } else if choices.isEmpty {
            reason = "当前分辨率、刷新率和传输曲线下没有其他可核实的格式。"
        } else {
            reason = nil
        }
        options = reason == nil ? choices : []
    }

    private func matches() -> Bool {
        ModeRecovery.canApply(display, among: DisplayCatalog.screens(includeModes: false))
            && ScalingTarget.connectedModel(display) == model
            && AdvancedDisplayAPI.signalPath(display.id) == path
    }

    func read() -> SignalLink? {
        guard matches(), let current = SignalAPI.read(display.id),
              DisplayCatalog.identity(display.id) == display.uuid else { return nil }
        return current
    }

    func apply(_ value: SignalMode, change: SignalChange) -> Bool {
        guard change.before == link, options.contains(change.proposed), matches(),
              let reading = DisplaySignal.read(at: path), reading.timingID == timing else { return false }
        let allowed = Set(reading.candidates.compactMap(\.link))
        return SignalAPI.submit(value, to: display.id) {
            guard let actual = read() else { return false }
            return change.canWrite(value, on: actual, allowed: allowed)
        }
    }
}
