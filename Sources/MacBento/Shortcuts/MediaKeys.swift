/**
 * [INPUT]: MediaKeyOptions 决定启用状态，WindowAccess 提供辅助功能授权状态。系统仅投递 systemDefined 事件。
 * [OUTPUT]: MediaKeys 按需挂载可撤销的事件源。MediaKeySequence 筛出按键后，在下一次主队列调度时调用工作区。
 * [POS]: 与 Carbon 自定快捷键共用调节、步长和反馈。关闭、失权或系统停用时释放事件源并作废待执行动作。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import Combine

@MainActor
final class MediaKeys: ObservableObject {
    static let shared = MediaKeys(defaults: .standard, trusted: { WindowAccess.trusted }, install: MediaKeyTap.install)
    enum Status: Equatable { case off, permission, listening, unavailable, interrupted }
    @Published private(set) var options: MediaKeyOptions
    @Published private(set) var status = Status.off

    private let defaults: UserDefaults
    private let trusted: () -> Bool
    private let install: () -> AnyCancellable?
    private var source: AnyCancellable?
    private var sequence = MediaKeySequence()
    private var perform: ((ShortcutAction) -> Void)?
    private var revision = 0

    init(defaults: UserDefaults, trusted: @escaping () -> Bool, install: @escaping () -> AnyCancellable?) {
        self.defaults = defaults
        self.trusted = trusted
        self.install = install
        options = .load(defaults)
    }

    func start(_ perform: @escaping (ShortcutAction) -> Void) {
        self.perform = perform
        refresh()
    }

    func configure(_ next: MediaKeyOptions) {
        guard options != next else { return }
        options = next
        options.save(defaults)
        invalidatePending()
        refresh()
    }

    func refresh() {
        guard options.active, perform != nil else { return stop(.off) }
        guard trusted() else { return stop(.permission) }
        if source == nil { source = install() }
        status = source == nil ? .unavailable : .listening
    }

    func shutdown() {
        perform = nil
        stop(.off)
    }

    func interrupt() { stop(.interrupted) }

    private func stop(_ next: Status) {
        invalidatePending()
        source?.cancel()
        source = nil
        status = next
    }

    private func invalidatePending() {
        revision &+= 1
        sequence = MediaKeySequence()
    }

    // MARK: - 回调只作按键判断。背光、音量和焦点查询均在返回系统之后进行。
    func consume(subtype: Int, data: Int, flags: NSEvent.ModifierFlags, recording: Bool) -> Bool {
        guard status == .listening else { return false }
        let result = sequence.receive(subtype: subtype, data: data, flags: flags,
                                      options: options, recording: recording)
        switch result {
        case .pass: return false
        case .consume: return true
        case .send(let action):
            let captured = revision
            DispatchQueue.main.async { [weak self] in
                guard let self, revision == captured, status == .listening else { return }
                perform?(action)
            }
            return true
        }
    }
}

// MARK: - 事件源只挂入主运行循环。不订阅常规键盘、鼠标或文字事件。
@MainActor
enum MediaKeyTap {
    static let mask = CGEventMask(1) << NSEvent.EventType.systemDefined.rawValue

    static func install() -> AnyCancellable? {
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                         options: .defaultTap, eventsOfInterest: mask, callback: { _, type, event, _ in
            let consumed = MainActor.assumeIsolated { () -> Bool in
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    MediaKeys.shared.interrupt()
                    return false
                }
                guard type.rawValue == NSEvent.EventType.systemDefined.rawValue,
                      let key = NSEvent(cgEvent: event), key.type == .systemDefined else { return false }
                return MediaKeys.shared.consume(subtype: Int(key.subtype.rawValue), data: key.data1,
                                                flags: key.modifierFlags, recording: ShortcutController.shared.recording != nil)
            }
            return consumed ? nil : Unmanaged.passUnretained(event)
        }, userInfo: nil) else { return nil }
        guard let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else {
            CFMachPortInvalidate(tap)
            return nil
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        let lifetime = AnyCancellable {
            CFMachPortInvalidate(tap)
            CFRunLoopSourceInvalidate(source)
        }
        return CGEvent.tapIsEnabled(tap: tap) ? lifetime : nil
    }
}
