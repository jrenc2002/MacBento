/**
 * [INPUT]: AppKit 提供本地按键和修饰键，Carbon 定义物理键码。
 * [OUTPUT]: ShortcutAction 提供双窗排列、交换与成对还原、五个模式收藏位、连续选档、原生与默认模式、模式往返、色彩收藏位及循环、临时防休眠、图片转换和纯文本入口并复用标准调节方向。ShortcutKey 区分录入命令、可注册按键及冲突。
 * [POS]: Shortcuts 的值类型边界。按物理键码识别功能键。录入命令不改变原有存档字段。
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
    case openPlainText, toggleAwake
    case previousProfile, nextProfile, profile1, profile2, profile3, profile4, profile5

    case defaultMode, nativeMode, nativeHiDPI, lastMode
    case mode1, mode2, mode3, mode4, mode5
    case scaleForward, scaleBackward
    case openImageExport
    case pairSideBySide, pairStacked, pairWideLeft, pairWideRight, pairSwap, pairRestore

    var stepsThroughScale: Bool { self == .scaleForward || self == .scaleBackward }

    var modeSlot: Int? {
        switch self {
        case .mode1: 1
        case .mode2: 2
        case .mode3: 3
        case .mode4: 4
        case .mode5: 5
        default: nil
        }
    }

    var profileChoice: ProfileQuickChoice? {
        switch self {
        case .previousProfile: .previous
        case .nextProfile: .next
        case .profile1: .slot(1)
        case .profile2: .slot(2)
        case .profile3: .slot(3)
        case .profile4: .slot(4)
        case .profile5: .slot(5)
        default: nil
        }
    }

    var windowPair: WindowPairAction? { WindowPairAction(rawValue: rawValue) }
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
        if let modeSlot { return "试用分辨率收藏 \(modeSlot)" }
        switch profileChoice {
        case .next: return "试用下一个色彩收藏"
        case .previous: return "试用上一个色彩收藏"
        case .slot(let slot): return "试用色彩收藏 \(slot)"
        case nil: return standardTitle
        }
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
        case .defaultMode: "试用默认分辨率"
        case .scaleForward: "连续选档 · 向右"
        case .scaleBackward: "连续选档 · 向左"
        case .nativeMode: "试用原生分辨率"
        case .nativeHiDPI: "试用原生半尺寸 HiDPI"
        case .lastMode: "切回上一次显示模式"
        case .toggleHiDPI: "切换 HiDPI"
        case .refreshRateUp: "提高刷新率"
        case .refreshRateDown: "降低刷新率"
        case .sleepDisplays: "立即让所有显示器睡眠"
        case .toggleAwake: "开始一小时防休眠或结束本次"
        case .restore: "恢复显示"
        case .showWindow: "显示主窗口"
        case .openLauncher: "快速启动"
        case .openPixel: "打开屏幕取色"
        case .openTiling: "打开快速分屏"
        case .openBattery: "查看电池状态"
        case .openActivity: "打开活动监控"
        case .openCapture: "打开截屏与录屏"
        case .openImageExport: "打开图片转换"
        case .openTextScan: "打开图片转文字"
        case .openQRCode: "打开二维码"
        case .openPlainText: "打开纯文本工具"
        default:
            if let windowTile { "分屏 · " + windowTile.title }
            else if let windowPair { "双窗分屏 · " + windowPair.title }
            else if let captureAction { (captureAction.recording ? "录屏 · " : "截屏 · ") + captureAction.title }
            else { rawValue }
        }
    }
}

struct ShortcutKey: Codable, Equatable {
    enum RecordingAction: Equatable {
        case bind, cancel, clear, passThrough, reject
    }

    let code: UInt16
    let modifiers: UInt32
    let keyName: String

    private static let flags: [(NSEvent.ModifierFlags, Int, String)] = [
        (.control, controlKey, "⌃"), (.option, optionKey, "⌥"),
        (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘")
    ]
    // Carbon 的功能键码不连续。方向键也会带有 AppKit 的 function 标志。
    private static let functionKeys = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20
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

    var recordingAction: RecordingAction {
        switch Int(code) {
        case kVK_VolumeUp, kVK_VolumeDown, kVK_Mute:
            return .passThrough
        case kVK_Tab where modifiers == 0 || modifiers == UInt32(shiftKey):
            return .passThrough
        case kVK_Escape where modifiers == 0:
            return .cancel
        case kVK_Delete, kVK_ForwardDelete:
            if modifiers == 0 { return .clear }
        default: break
        }
        let modified = modifiers & UInt32(cmdKey | controlKey | optionKey) != 0
        return modified || Self.functionKeys.contains(Int(code)) ? .bind : .reject
    }

    var valid: Bool { recordingAction == .bind }

    func conflicts(withMenuKey equivalent: String, flags: NSEvent.ModifierFlags) -> Bool {
        guard !equivalent.isEmpty,
              Self(code: code, flags: flags, characters: equivalent).modifiers == modifiers else { return false }
        // 菜单用连续的 Unicode 专用字符表示功能键，不使用 F1 等显示名称。
        if let index = Self.functionKeys.firstIndex(of: Int(code)) {
            return equivalent.utf16.count == 1 && equivalent.utf16.first == UInt16(NSF1FunctionKey) + UInt16(index)
        }
        return equivalent.uppercased() == keyName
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
        case kVK_Escape: return "Esc"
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
        if let index = functionKeys.firstIndex(of: code) { return "F\(index + 1)" }
        guard let characters, !characters.isEmpty else { return "键 \(code)" }
        return characters.uppercased()
    }
}
