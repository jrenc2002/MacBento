/**
 * [INPUT]: AppStorage 保存屏幕提示的四项偏好。AppKit 按主屏在前的顺序提供桌面快照。
 * [OUTPUT]: FeedbackOptions 提供原生表单分区。FeedbackTarget 与 FeedbackPlacement 计算显示目标及窗口位置。
 * [POS]: Shortcuts 的提示设置。选屏只决定提示出现的位置，不改变亮度键或音量键的调节目标。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

enum FeedbackTarget: String, CaseIterable {
    case pointer, main, adjusted

    static let key = "shortcuts.feedback.target"

    var title: String {
        switch self {
        case .pointer: "鼠标所在屏幕"
        case .main: "主屏幕"
        case .adjusted: "受调节屏幕"
        }
    }

    // NSScreen.screens 首项是主屏。NSScreen.main 随焦点窗口改变。
    func index(in screens: [(id: CGDirectDisplayID?, frame: CGRect)], pointer: CGPoint,
               displayID: CGDirectDisplayID?) -> Int? {
        if self == .adjusted, let displayID,
           let index = screens.firstIndex(where: { $0.id == displayID }) { return index }
        if self != .main, let index = screens.firstIndex(where: { $0.frame.contains(pointer) }) {
            return index
        }
        return screens.indices.first
    }
}

enum FeedbackPlacement: String, CaseIterable {
    case top, topRight, bottom

    static let key = "shortcuts.feedback.placement"
    static let size = CGSize(width: 260, height: 78)

    var title: String {
        switch self {
        case .top: "顶部居中"
        case .topRight: "右上角"
        case .bottom: "底部居中"
        }
    }

    // 使用 AppKit 左下角坐标。只在可用桌面容纳不下面板时等比缩小。
    func frame(in visible: CGRect) -> CGRect? {
        guard !visible.isEmpty, !visible.isInfinite else { return nil }
        let scale = min(1, visible.width / Self.size.width, visible.height / Self.size.height)
        let width = Self.size.width * scale
        let height = Self.size.height * scale
        let inset = min(20, (visible.width - width) / 2, (visible.height - height) / 2)
        let x = self == .topRight ? visible.maxX - width - inset : visible.midX - width / 2
        let bottom = min(visible.height * 0.12, (visible.height - height) / 2)
        let y = self == .bottom ? visible.minY + bottom : visible.maxY - height - inset
        return CGRect(x: x, y: y, width: width, height: height)
    }
}

// MARK: - 两个视图共用相同的读数偏好，隐藏提示后不保留额外观察者。
struct FeedbackAppearance: DynamicProperty {
    @AppStorage("shortcuts.feedback.segmented") var segmented = false
    @AppStorage("shortcuts.feedback.percentage") var percentage = true
}

struct FeedbackOptions: View {
    @AppStorage(FeedbackTarget.key) private var target = FeedbackTarget.pointer
    @AppStorage(FeedbackPlacement.key) private var placement = FeedbackPlacement.bottom
    private var appearance = FeedbackAppearance()

    var body: some View {
        Section("屏幕提示") {
            Picker("显示屏幕", selection: $target) {
                ForEach(FeedbackTarget.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Picker("提示位置", selection: $placement) {
                ForEach(FeedbackPlacement.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Picker("进度条", selection: appearance.$segmented) {
                Text("连续").tag(false)
                Text("16 段").tag(true)
            }
            Toggle("显示百分比", isOn: appearance.$percentage)
            if target == .adjusted {
                Text("没有对应屏幕时，提示跟随鼠标。")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}
