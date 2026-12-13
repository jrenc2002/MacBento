/**
 * [INPUT]: 传入当前屏幕快照与目标模式。XDR 试用占用显示设置时不切换。ModeSwitch 保留原生模式和设备身份。ModePreferences 提供保护项。
 * [OUTPUT]: ModeTrial 用连续时钟限制 15 秒确认期。仅在手动保留并核实成功后记住本次与上一次模式。自动试用只暂撤该屏的分辨率和刷新率保护。
 * [POS]: 窗口、菜单和屏幕保护共用唯一试用。后台自动恢复不能覆盖后续手动选择。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit

struct ModeSwitch {
    let read: () -> DisplayMode?
    let apply: () -> Bool
    let undo: () -> Bool

    static func prepare(_ screen: DisplayInfo, _ target: DisplayMode) -> Self? {
        let id = screen.id
        func matches() -> Bool { DisplayCatalog.isOnline(id) && DisplayCatalog.identity(id) == screen.uuid }
        guard matches(), let previous = CGDisplayCopyDisplayMode(id), DisplayMode(previous) == screen.current,
              let next = DisplayCatalog.available(id).first(where: { DisplayMode($0) == target }) else { return nil }
        return Self(
            read: { matches() ? CGDisplayCopyDisplayMode(id).map(DisplayMode.init) : nil },
            apply: { matches() && CGDisplaySetDisplayMode(id, next, nil) == .success },
            undo: { matches() && CGDisplaySetDisplayMode(id, previous, nil) == .success }
        )
    }
}

@MainActor
final class ModeTrial: ObservableObject {
    @Published private(set) var remaining = 0
    @Published var error: String?
    let preferences: ModePreferences
    private let prepare: (DisplayInfo, DisplayMode) -> ModeSwitch?
    private var active: (screen: DisplayInfo, mode: DisplayMode, change: ModeSwitch, rule: ModeProtection?, end: ContinuousClock.Instant)?
    private var deadline: Task<Void, Never>?
    private var accepted: [String: (before: DisplayMode, after: DisplayMode)] = [:]
    var pending: Bool { active != nil }

    func previous(on display: DisplayInfo) -> DisplayMode? {
        guard let pair = accepted[display.uuid], pair.after == display.current else { return nil }
        return pair.before
    }

    var automatic: Bool { active?.rule != nil }
    var recoveringUUID: String? { automatic ? active?.screen.uuid : nil }

    init(defaults: UserDefaults = .standard, prepare: @escaping (DisplayInfo, DisplayMode) -> ModeSwitch? = ModeSwitch.prepare) {
        preferences = ModePreferences(defaults: defaults)
        self.prepare = prepare
    }

    func preview(_ mode: DisplayMode, on display: DisplayInfo, restoring rule: ModeProtection? = nil) {
        guard !pending, XDRTrial.current == nil, display.current != mode else { return }
        guard let change = prepare(display, mode), change.read() == display.current else {
            error = "屏幕或显示模式已变化。请刷新后重试。"
            return
        }
        // 只撤下模式保护。退出或崩溃后不会再次自动请求同一错误模式。
        if let rule {
            guard preferences[display.uuid] == rule, rule.target(on: display) == mode else { return }
            preferences[display.uuid] = rule.withoutMode
        }
        guard change.apply() else {
            error = "系统拒绝切换显示模式。" + (rule == nil ? "" : "已停用该屏的模式保护。")
            return
        }
        error = nil
        let end = ContinuousClock.now.advanced(by: .seconds(15))
        active = (display, mode, change, rule, end)
        remaining = 15
        deadline = Task { [weak self] in
            for value in (0..<15).reversed() {
                do {
                    try await Task.sleep(until: end.advanced(by: .seconds(-value)), clock: .continuous)
                } catch { return }
                guard let self, !Task.isCancelled else { return }
                if value == 0 || .now >= end {
                    self.revert()
                    return
                }
                self.remaining = value
            }
        }
    }

    func keep(at instant: ContinuousClock.Instant = .now) {
        guard let active else { return }
        // 主线程繁忙或睡眠时倒计时界面会停留在旧值。保留动作自行复核期限。
        guard instant < active.end else {
            revert()
            return
        }
        guard active.change.read() == active.mode else {
            error = "未能核实目标模式，无法保留。"
            revert()
            return
        }
        if let rule = active.rule {
            var current = preferences[active.screen.uuid]
            if !current.protectsMode {
                current.resolution = rule.resolution
                current.milliHz = rule.milliHz
                preferences[active.screen.uuid] = current
            }
        } else {
            preferences.accept(active.mode, for: active.screen.uuid)
            accepted[active.screen.uuid] = (active.screen.current, active.mode)
        }
        finish()
    }

    func revert() {
        guard let active else { return }
        defer { finish() }
        // 断开、换屏或用户又选了第三种模式时不覆盖当前桌面。
        guard let current = active.change.read() else {
            error = "无法核实原屏幕，请检查当前显示模式。"
            return
        }
        guard current == active.mode || current == active.screen.current else {
            error = "屏幕已切换到其他模式，已停止还原。"
            return
        }
        if !active.change.undo() {
            error = "未能恢复原模式，请打开系统设置检查显示器。"
        }
    }

    private func finish() {
        deadline?.cancel()
        deadline = nil
        active = nil
        remaining = 0
    }
}
