/**
 * [INPUT]: 按下时锁定指针屏、当前档位、范围与单位。Carbon 松键事件开始倒计时。屏幕与会话通知作废暂选。
 * [OUTPUT]: ScaleKeyPreview 只在最后一次松键后交付一次仍可用的目标。Workspace 负责再次核实桌面并调用 ModeTrial。
 * [POS]: 连续选档只改内存中的索引。闲置时不持有屏幕快照、计时任务或通知订阅。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import Combine

struct ScalePick {
    let display: DisplayInfo
    let scale: ScalePresentation
    private(set) var index: Int
    var mode: DisplayMode { scale.modes[index] }
    var changed: Bool { mode != display.current }

    init?(_ screen: DisplayInfo, unit: ScaleUnit, limits: ScaleLimits = .init()) {
        display = screen
        scale = ScalePresentation(screen, unit: unit, limits: limits)
        guard let start = scale.modes.firstIndex(of: screen.current) else { return nil }
        index = start
    }

    var notable: Bool {
        guard let flags = display.scaleReference else { return false }
        return mode == display.current ||
            (mode.pixelWidth == flags.nativeWidth && mode.pixelHeight == flags.nativeHeight) ||
            (mode.width == flags.defaultWidth && mode.height == flags.defaultHeight)
    }

    mutating func move(_ action: ShortcutAction) -> Bool {
        guard action.stepsThroughScale else { return false }
        let next = index + (action == .scaleForward ? 1 : -1)
        guard scale.modes.indices.contains(next) else { return false }
        index = next
        return true
    }

    func matches(_ other: DisplayInfo, unit: ScaleUnit, limits: ScaleLimits) -> Bool {
        display.uuid == other.uuid && display.id == other.id && display.current == other.current &&
            scale.unit == unit && display.scaleReference == other.scaleReference &&
            scale.modes == ScalePresentation(other, unit: unit, limits: limits).modes
    }

    func target(in screens: [DisplayInfo], unit: ScaleUnit, limits: ScaleLimits = .init()) -> DisplayInfo? {
        let candidates = screens.filter { $0.uuid == display.uuid }
        guard changed, candidates.count == 1, let screen = candidates.first, matches(screen, unit: unit, limits: limits)
        else { return nil }
        return screen
    }
}

@MainActor
final class ScaleKeyPreview {
    private(set) var pick: ScalePick?
    private var held: ShortcutAction?
    private var timer: Task<Void, Never>?
    private var observers = Set<AnyCancellable>()
    private let events: NotificationCenter?

    init(events: NotificationCenter? = nil) {
        self.events = events
    }

    // MARK: - 一个任务只负责连按或松键后的等待。漏掉松键时丢弃暂选。
    func press(_ action: ShortcutAction, screen: DisplayInfo, unit: ScaleUnit,
               limits: ScaleLimits = .init(), show: @escaping (ScalePick) -> Void) {
        guard action.stepsThroughScale, held != action else { return }
        timer?.cancel()
        if pick?.matches(screen, unit: unit, limits: limits) != true {
            pick = ScalePick(screen, unit: unit, limits: limits)
        }
        guard pick != nil else { cancel(); return }
        if observers.isEmpty { observe() }
        held = action
        _ = pick?.move(action)
        if let pick { show(pick) }
        let expires = ContinuousClock.now.advanced(by: .seconds(15))
        timer = Task { [weak self] in
            var pause = Duration.milliseconds(400)
            while !Task.isCancelled {
                do { try await Task.sleep(for: pause) } catch { return }
                guard let self, !Task.isCancelled else { return }
                guard ContinuousClock.now < expires else { cancel(); return }
                guard pick?.move(action) == true, let pick else {
                    // 已到边界，不再刷新。只保留等待松键的期限。
                    do { try await Task.sleep(until: expires, clock: .continuous) } catch { return }
                    if !Task.isCancelled { cancel() }
                    return
                }
                show(pick)
                pause = .milliseconds(pick.notable ? 420 : 130)
            }
        }
    }

    func release(_ action: ShortcutAction, delay: Duration = .seconds(1), apply: @escaping (ScalePick) -> Void) {
        guard held == action else { return }
        held = nil
        timer?.cancel()
        guard pick?.changed == true else { cancel(); return }
        let end = ContinuousClock.now.advanced(by: delay)
        timer = Task { [weak self] in
            do { try await Task.sleep(until: end, clock: .continuous) } catch { return }
            guard let self, !Task.isCancelled, let pick else { return }
            cancel()
            guard ContinuousClock.now < end.advanced(by: .seconds(1)) else { return }
            apply(pick)
        }
    }

    func cancel() {
        held = nil
        timer?.cancel()
        timer = nil
        pick = nil
        observers.removeAll()
    }

    private func observe() {
        let center = events ?? NSWorkspace.shared.notificationCenter
        let watched = [
            (events ?? NotificationCenter.default).publisher(for: NSApplication.didChangeScreenParametersNotification),
            center.publisher(for: NSWorkspace.willSleepNotification),
            center.publisher(for: NSWorkspace.screensDidSleepNotification),
            center.publisher(for: NSWorkspace.sessionDidResignActiveNotification),
            center.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
        ]
        for event in watched {
            event.receive(on: RunLoop.main).sink { [weak self] _ in self?.cancel() }.store(in: &observers)
        }
    }
}
