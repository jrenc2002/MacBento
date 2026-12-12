/**
 * [INPUT]: Carbon 注册全局热键，AppKit 只在编辑时接收本地按键。ShortcutKey 判定录入动作和冲突。
 * [OUTPUT]: ShortcutController 判断启动需求，分发已注册动作和连续选档的松键事件，保存或清除绑定，向提示窗传递读数与受调节屏幕。
 * [POS]: Shortcuts 的注册边界。替换前先试注册新组合，失败时保留原组合。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import Carbon.HIToolbox

@MainActor
final class ShortcutController: ObservableObject {
    static let shared = ShortcutController()
    nonisolated private static let signature: OSType = 0x4F424448 // OBDH
    static let bindingsKey = "shortcuts.bindings"
    static func needsLaunch(in defaults: UserDefaults) -> Bool {
        guard let data = defaults.data(forKey: bindingsKey) else { return false }
        // 损坏的配置仍走正常启动路径，由控制器提示读取失败。
        guard let saved = try? JSONDecoder().decode([ShortcutAction: ShortcutKey].self, from: data) else { return true }
        return !saved.isEmpty
    }

    private static let feedbackKey = "shortcuts.feedback"
    private var perform: ((ShortcutAction) -> Void)?
    private var release: ((ShortcutAction) -> Void)?
    private var eventHandler: EventHandlerRef?
    private var monitor: Any?
    private var hotKeys: [ShortcutAction: EventHotKeyRef] = [:]
    private let feedback = ShortcutFeedback()

    @Published private(set) var bindings: [ShortcutAction: ShortcutKey] = [:]
    @Published private(set) var recording: ShortcutAction?
    @Published private(set) var errors: [ShortcutAction: String] = [:]
    @Published private(set) var setupError: String?
    var canRecord: Bool { eventHandler != nil }
    @Published var feedbackEnabled: Bool {
        didSet {
            UserDefaults.standard.set(feedbackEnabled, forKey: Self.feedbackKey)
            if !feedbackEnabled { feedback.hide() }
        }
    }

    private init() {
        feedbackEnabled = UserDefaults.standard.object(forKey: Self.feedbackKey) as? Bool ?? true
        if let data = UserDefaults.standard.data(forKey: Self.bindingsKey) {
            do {
                bindings = try JSONDecoder().decode([ShortcutAction: ShortcutKey].self, from: data)
            } catch {
                setupError = "无法读取已存的快捷键。请重新设置。"
            }
        }
    }

    func start(perform: @escaping (ShortcutAction) -> Void, release: @escaping (ShortcutAction) -> Void) {
        self.perform = perform
        self.release = release
        guard eventHandler == nil else { return }
        var types = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var key = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &key)
            guard result == noErr, key.signature == ShortcutController.signature else {
                return OSStatus(eventNotHandledErr)
            }
            let index = Int(key.id)
            let released = GetEventKind(event) == UInt32(kEventHotKeyReleased)
            MainActor.assumeIsolated { ShortcutController.shared.receive(index, released: released) }
            return noErr
        }, types.count, &types, nil, &eventHandler)
        guard status == noErr else {
            setupError = "系统无法接收快捷键，错误码 \(status)。"
            return
        }
        for (action, key) in bindings { register(key, for: action) }
    }

    func showFeedback(symbol: String, title: String, value: Double?, displayID: CGDirectDisplayID? = nil) {
        guard feedbackEnabled else { return }
        feedback.show(symbol: symbol, title: title, value: value, displayID: displayID)
    }

    // MARK: - 编辑时只监听当前应用

    func record(_ action: ShortcutAction) {
        let wasRecording = recording == action
        cancelRecording()
        guard !wasRecording else { return }
        recording = action
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.isARepeat { return nil }
            let key = ShortcutKey(code: event.keyCode, flags: event.modifierFlags,
                                  characters: event.characters(byApplyingModifiers: []))
            let handled = MainActor.assumeIsolated {
                guard let self, self.recording == action else { return false }
                switch key.recordingAction {
                case .cancel:
                    self.cancelRecording()
                case .clear:
                    self.clear(action)
                case .passThrough:
                    self.cancelRecording()
                    return false
                case .reject:
                    NSSound.beep()
                case .bind:
                    self.cancelRecording()
                    self.register(key, for: action)
                }
                return true
            }
            return handled ? nil : event
        }
    }

    func cancelRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = nil
    }

    func clear(_ action: ShortcutAction) {
        cancelRecording()
        if let ref = hotKeys.removeValue(forKey: action) { UnregisterEventHotKey(ref) }
        errors[action] = nil
        bindings[action] = nil
        save()
    }

    private func receive(_ index: Int, released: Bool) {
        guard ShortcutAction.allCases.indices.contains(index) else { return }
        let action = ShortcutAction.allCases[index]
        guard hotKeys[action] != nil else { return }
        if released {
            if action.stepsThroughScale { release?(action) }
            return
        }
        // 系统优先发送已注册的组合。录入期间禁止执行对应的屏幕操作。
        if let recording, let key = bindings[action] {
            cancelRecording()
            register(key, for: recording)
        } else {
            perform?(action)
        }
    }

    // MARK: - 注册成功后再保存

    private func register(_ key: ShortcutKey, for action: ShortcutAction) {
        guard let index = ShortcutAction.allCases.firstIndex(of: action) else { return }
        if let other = bindings.first(where: { $0.key != action && $0.value == key }) {
            errors[action] = "此组合已用于「\(other.key.title)」。"
            return
        }
        if key == bindings[action], hotKeys[action] != nil {
            errors[action] = nil
            return
        }
        guard key.valid else {
            errors[action] = "请使用 F1 至 F20，或配合 ⌃、⌥、⌘ 录入。"
            return
        }
        guard !isReserved(key) else {
            errors[action] = "此组合已用于系统或菜单命令。"
            return
        }
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: Self.signature, id: UInt32(index))
        let result = RegisterEventHotKey(UInt32(key.code), key.modifiers, id,
                                         GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &ref)
        guard result == noErr, let ref else {
            errors[action] = "无法注册 \(key.label)。请换一个组合（\(result)）。"
            return
        }
        if let previous = hotKeys.updateValue(ref, forKey: action) { UnregisterEventHotKey(previous) }
        errors[action] = nil
        if bindings[action] != key {
            bindings[action] = key
            save()
        }
    }

    private func isReserved(_ key: ShortcutKey) -> Bool {
        var list: Unmanaged<CFArray>?
        if CopySymbolicHotKeys(&list) == noErr,
           let entries = list?.takeRetainedValue() as? [[String: Any]],
           key.conflicts(with: entries) { return true }
        func contains(_ menu: NSMenu) -> Bool {
            for item in menu.items {
                if let submenu = item.submenu, contains(submenu) { return true }
                if key.conflicts(withMenuKey: item.keyEquivalent, flags: item.keyEquivalentModifierMask) {
                    return true
                }
            }
            return false
        }
        return NSApp.mainMenu.map(contains) ?? false
    }

    private func save() {
        do {
            if bindings.isEmpty {
                UserDefaults.standard.removeObject(forKey: Self.bindingsKey)
            } else {
                let data = try JSONEncoder().encode(bindings)
                UserDefaults.standard.set(data, forKey: Self.bindingsKey)
            }
            setupError = nil
        } catch {
            setupError = "无法保存快捷键。\(error.localizedDescription)"
        }
    }
}
