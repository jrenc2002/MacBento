/**
 * [INPUT]: 工作区报告桌面变化。启用保护后才订阅唤醒与其他试用结束事件。ModePreferences 提供精确目标。
 * [OUTPUT]: ModeRecovery 等桌面稳定后先检查旋转和 HDR，再检查分辨率与刷新率。一次只试用一项画面设置或一组模式。权限和设备条件不满足时保留当前画面。
 * [POS]: 复用指定屏幕的 DisplayTrial 和 ModeTrial。试用期间暂停其他恢复。只发起试用，不直接切换系统模式。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI
import Combine

@MainActor
final class ModeRecovery {
    let trial: ModeTrial
    private var observers = Set<AnyCancellable>()
    private var pendingCheck: Task<Void, Never>?
    private var panel: NSPanel?

    init(trial: ModeTrial) {
        self.trial = trial
    }

    func start(bypass: Bool) {
        if bypass { trial.preferences.clear() }
        update()
    }

    func update() {
        pendingCheck?.cancel()
        pendingCheck = nil
        guard !trial.pending else { return }
        guard trial.preferences.enabled else {
            observers.removeAll()
            return
        }
        if observers.isEmpty { observe() }
        // 一次插拔通常有多次通知。只核对最后一次事件之后仍存在的桌面。
        pendingCheck = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            guard let self, !Task.isCancelled, !trial.pending,
                  LayoutSession.shared.deadline == nil, !DisplayTrial.shared.busy else { return }
            guard ColorController.current?.trialID == nil else { return }
            let screens = DisplayCatalog.screens()
            if restoreAppearance(screens: screens) { return }
            if let (screen, target) = restore(screens: screens) {
                present(screen, target)
            }
        }
    }

    private func observe() {
        let center = NSWorkspace.shared.notificationCenter
        Publishers.Merge(center.publisher(for: NSWorkspace.didWakeNotification),
                         center.publisher(for: NSWorkspace.screensDidWakeNotification))
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.update() }.store(in: &observers)
        LayoutSession.shared.$deadline.dropFirst().filter { $0 == nil }
            .sink { [weak self] _ in self?.update() }.store(in: &observers)
        DisplayTrial.shared.$busy.dropFirst().filter { !$0 }
            .sink { [weak self] _ in self?.update() }.store(in: &observers)
        trial.$remaining.dropFirst().filter { $0 == 0 }
            .sink { [weak self] _ in
                self?.panel?.close()
                self?.panel = nil
                self?.update()
            }.store(in: &observers)
    }

    static func canApply(_ screen: DisplayInfo, among screens: [DisplayInfo]) -> Bool {
        let id = screen.id
        return screens.filter { $0.uuid == screen.uuid }.map(\.id) == [id]
            && DisplayCatalog.identity(id) == screen.uuid
            && DisplayCatalog.isOnline(id) && CGDisplayIsActive(id) == 1
            && CGDisplayIsAsleep(id) == 0 && CGDisplayIsInMirrorSet(id) == 0
            && CGDisplayCopyDisplayMode(id).map(DisplayMode.init) == screen.current
    }

    // MARK: - 旋转和 HDR 都会改变可选模式。每次确认后重新取样，不沿用切换前的桌面。
    private func restoreAppearance(screens: [DisplayInfo]) -> Bool {
        for screen in screens {
            let rule = trial.preferences[screen.uuid]
            guard rule.protectsAppearance, Self.canApply(screen, among: screens),
                  let value = rule.nextAppearance(in: AdvancedDisplayAPI.snapshot(screen.id)) else { continue }
            DisplayTrial.shared.begin(value, for: screen.id, recovery: trial.preferences, expected: screen.uuid)
            if DisplayTrial.shared.busy { return true }
        }
        return false
    }

    func restore(screens: [DisplayInfo]) -> (DisplayInfo, DisplayMode)? {
        guard !trial.pending else { return nil }
        for screen in screens {
            let rule = trial.preferences[screen.uuid]
            guard let target = rule.target(on: screen), Self.canApply(screen, among: screens) else { continue }
            trial.preview(target, on: screen, restoring: rule)
            guard trial.automatic else { continue }
            return (screen, target)
        }
        return nil
    }

    private func present(_ screen: DisplayInfo, _ target: DisplayMode) {
        let content = NSHostingView(rootView: VStack(alignment: .leading, spacing: 10) {
            Text("保留「\(screen.name)」的显示模式？").font(.headline).lineLimit(2)
            Text(target.title + " · " + target.rate).monospacedDigit()
            Text("还原或超时后，将停用这台显示器的模式保护。").foregroundStyle(.secondary)
            TrialBanner(trial: trial)
        }.padding(18).frame(width: 380))
        let window = NSPanel(contentRect: NSRect(origin: .zero, size: content.fittingSize),
                             styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "模式保护"
        window.contentView = content
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.level = .floating
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.center()
        window.orderFrontRegardless()
        panel = window
    }
}
