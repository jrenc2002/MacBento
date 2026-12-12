/**
 * [INPUT]: AppKit 提供本地按键和修饰键，Carbon 定义物理键码。
 * [OUTPUT]: ShortcutAction 复用标准动作的选屏与方向，分别计算标准和微调幅度。ShortcutKey 转换系统热键。
 * [POS]: Shortcuts 的值类型边界。物理组合决定冲突，界面文字只用于显示。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import Carbon.HIToolbox

enum ShortcutAction: String, CaseIterable, Codable {
    case brighter, dimmer, volumeUp, volumeDown, mute, largerText, moreSpace, restore, showWindow

    case backlightUp, backlightDown, panelUp, panelDown
    case previousFavorite, nextFavorite, toggleHiDPI, refreshRateUp, refreshRateDown, sleepDisplays
    case openLauncher, openPixel, openTiling
    case tileLeft, tileRight, tileTop, tileBottom
    case tileTopLeft, tileTopRight, tileBottomLeft, tileBottomRight
    case tileFirst, tileMiddle, tileLast, tileFirstTwo, tileLastTwo
    case tileMaximize, tileCenter, tilePrevious, tileNext, tileRestore
    case openBattery, openCapture, openTextScan
    case captureScreen, captureArea, captureWindow, recordScreen, recordArea, captureToolbar
    case openActivity, openQRCode
    case combinedUp, combinedDown
    case fineBrighter, fineDimmer, fineVolumeUp, fineVolumeDown
    case fineBacklightUp, fineBacklightDown, finePanelUp, finePanelDown, fineCombinedUp, fineCombinedDown

    var windowTile: WindowTile? { WindowTile(rawValue: rawValue) }
    var captureAction: CaptureAction? { CaptureAction(rawValue: rawValue) }

    var standardAction: Self {
        switch self {
        case .fineBrighter: .brighter
        case .fineDimmer: .dimmer
        case .fineVolumeUp: .volumeUp
        case .fineVolumeDown: .volumeDown
        case .fineBacklightUp: .backlightUp
        case .fineBacklightDown: .backlightDown
        case .finePanelUp: .panelUp
        case .finePanelDown: .panelDown
        case .fineCombinedUp: .combinedUp
        case .fineCombinedDown: .combinedDown
        default: self
        }
    }

    func delta(using steps: AdjustmentSteps) -> Double? {
        let step = self == standardAction ? steps.standardFraction : steps.fineFraction
        switch standardAction {
        case .brighter, .backlightUp, .panelUp, .combinedUp, .volumeUp: return step
        case .dimmer, .backlightDown, .panelDown, .combinedDown, .volumeDown: return -step
        default: return nil
        }
    }

    var title: String {
        if self != standardAction { return "微调 · " + standardAction.title }
        return standardTitle
    }

    private var standardTitle: String {
        switch self {
        case .combinedUp: "提高组合亮度"
        case .combinedDown: "降低组合亮度"
        case .backlightUp: "提高硬件亮度"
        case .backlightDown: "降低硬件亮度"
        case .panelUp: "提高内建屏硬件亮度"
        case .panelDown: "降低内建屏硬件亮度"
        case .brighter: "提高软件亮度"
        case .dimmer: "降低软件亮度"
        case .volumeUp: "提高音量"
        case .volumeDown: "降低音量"
        case .mute: "静音或取消静音"
        case .largerText: "放大文字"
        case .moreSpace: "增加显示空间"
        case .previousFavorite: "上一个收藏分辨率"
        case .nextFavorite: "下一个收藏分辨率"
        case .toggleHiDPI: "切换 HiDPI"
        case .refreshRateUp: "提高刷新率"
        case .refreshRateDown: "降低刷新率"
        case .sleepDisplays: "立即让所有显示器睡眠"
        case .restore: "恢复显示"
        case .showWindow: "显示主窗口"
        case .openLauncher: "快速启动"
        case .openPixel: "打开屏幕取色"
        case .openTiling: "打开快速分屏"
        case .openBattery: "查看电池状态"
        case .openActivity: "打开活动监控"
        case .openCapture: "打开截屏与录屏"
        case .openTextScan: "打开图片转文字"
        case .openQRCode: "打开二维码"
        default:
            if let windowTile { "分屏 · " + windowTile.title }
            else if let captureAction { (captureAction.recording ? "录屏 · " : "截屏 · ") + captureAction.title }
            else { rawValue }
        }
    }
}

struct ShortcutKey: Codable, Equatable {
    let code: UInt16
    let modifiers: UInt32
    let keyName: String

    private static let flags: [(NSEvent.ModifierFlags, Int, String)] = [
        (.control, controlKey, "⌃"), (.option, optionKey, "⌥"),
        (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘")
    ]

    init(code: UInt16, flags: NSEvent.ModifierFlags, characters: String?) {
        self.code = code
        modifiers = Self.flags.reduce(UInt32(0)) {
            flags.contains($1.0) ? $0 | UInt32($1.1) : $0
        }
        keyName = Self.name(of: Int(code), characters: characters)
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.code == rhs.code && lhs.modifiers == rhs.modifiers
    }

    var label: String {
        Self.flags.filter { modifiers & UInt32($0.1) != 0 }.map { $0.2 }.joined() + keyName
    }

    var valid: Bool {
        modifiers & UInt32(cmdKey | controlKey | optionKey) != 0
    }

    func conflicts(with entries: [[String: Any]]) -> Bool {
        entries.contains { row in
            guard row[kHISymbolicHotKeyEnabled as String] as? Bool == true,
                  (row[kHISymbolicHotKeyCode as String] as? NSNumber)?.intValue == Int(code),
                  let flags = row[kHISymbolicHotKeyModifiers as String] as? NSNumber else { return false }
            return flags.uint32Value & UInt32(cmdKey | controlKey | optionKey | shiftKey) == modifiers
        }
    }

    private static func name(of code: Int, characters: String?) -> String {
        switch code {
        case kVK_Space: return "空格"
        case kVK_Return: return "↩"
        case kVK_Tab: return "⇥"
        case kVK_Delete: return "⌫"
        case kVK_ForwardDelete: return "⌦"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        case kVK_Home: return "↖"
        case kVK_End: return "↘"
        case kVK_PageUp: return "⇞"
        case kVK_PageDown: return "⇟"
        default: break
        }
        let functionKeys = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7,
                            kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12, kVK_F13, kVK_F14,
                            kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20]
        if let index = functionKeys.firstIndex(of: code) { return "F\(index + 1)" }
        guard let characters, !characters.isEmpty else { return "键 \(code)" }
        return characters.uppercased()
    }
}
