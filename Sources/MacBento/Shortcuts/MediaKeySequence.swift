/**
 * [INPUT]: IOKit 规定顶排媒体键编号。AppKit 提供系统事件的子类型、按键状态和修饰键。
 * [OUTPUT]: MediaKeyOptions 保存两类按键选择。MediaKeySequence 将一次按下、重复与松开配对，向工作区交付调节动作。
 * [POS]: 仅识别亮度、音量和静音。其他键直接交还系统。单次按下的重复事件沿用首次选择。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import IOKit.hidsystem

struct MediaKeyOptions: Equatable {
    enum Brightness: String, CaseIterable {
        case system, hardware, software, combined

        var title: String {
            switch self {
            case .system: "交给 macOS"
            case .hardware: "硬件背光"
            case .software: "软件调光"
            case .combined: "组合亮度"
            }
        }
    }

    var brightness: Brightness = .system
    var audio = false
    var active: Bool { audio || brightness != .system }

    private static let brightnessKey = "shortcuts.media.brightness"
    private static let audioKey = "shortcuts.media.audio"

    static func load(_ defaults: UserDefaults) -> Self {
        let saved = defaults.string(forKey: brightnessKey).flatMap(Brightness.init(rawValue:))
        return Self(brightness: saved ?? .system, audio: defaults.bool(forKey: audioKey))
    }

    func save(_ defaults: UserDefaults) {
        if brightness == .system { defaults.removeObject(forKey: Self.brightnessKey) }
        else { defaults.set(brightness.rawValue, forKey: Self.brightnessKey) }
        if audio { defaults.set(true, forKey: Self.audioKey) }
        else { defaults.removeObject(forKey: Self.audioKey) }
    }

    func action(_ code: Int32, flags: NSEvent.ModifierFlags) -> ShortcutAction? {
        let modifiers = flags.intersection([.command, .control, .option, .shift])
        let fine = modifiers == [.option, .shift]
        guard modifiers.isEmpty || fine else { return nil }
        switch code {
        case NX_KEYTYPE_SOUND_UP where audio: return fine ? .fineVolumeUp : .volumeUp
        case NX_KEYTYPE_SOUND_DOWN where audio: return fine ? .fineVolumeDown : .volumeDown
        case NX_KEYTYPE_MUTE where audio && !fine: return .mute
        case NX_KEYTYPE_BRIGHTNESS_UP, NX_KEYTYPE_BRIGHTNESS_DOWN:
            let up = code == NX_KEYTYPE_BRIGHTNESS_UP
            switch brightness {
            case .system: return nil
            case .hardware: return fine ? (up ? .fineBacklightUp : .fineBacklightDown) : (up ? .backlightUp : .backlightDown)
            case .software: return fine ? (up ? .fineBrighter : .fineDimmer) : (up ? .brighter : .dimmer)
            case .combined: return fine ? (up ? .fineCombinedUp : .fineCombinedDown) : (up ? .combinedUp : .combinedDown)
            }
        default: return nil
        }
    }
}

struct MediaKeySequence {
    enum Result: Equatable { case pass, consume, send(ShortcutAction) }
    private var held = [Int32: ShortcutAction]()

    // MARK: - data1 的高 16 位为按键编号，低 16 位为状态与重复标志。
    mutating func receive(subtype: Int, data: Int, flags: NSEvent.ModifierFlags,
                          options: MediaKeyOptions, recording: Bool) -> Result {
        guard subtype == NX_SUBTYPE_AUX_CONTROL_BUTTONS else { return .pass }
        let code = Int32((data >> 16) & 0xffff)
        let state = Int32((data >> 8) & 0xff)
        if state == NX_KEYUP {
            return held.removeValue(forKey: code) == nil ? .pass : .consume
        }
        guard state == NX_KEYDOWN else { return .pass }
        if data & 1 != 0 {
            guard let action = held[code] else { return .pass }
            return action == .mute || recording ? .consume : .send(action)
        }
        held[code] = nil
        guard !recording, let action = options.action(code, flags: flags) else { return .pass }
        held[code] = action
        return .send(action)
    }
}
