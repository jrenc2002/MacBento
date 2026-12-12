/**
 * [INPUT]: 使用 AppKit 自动布局、系统图标和原生滑块。
 * [OUTPUT]: MenuControls 生成弹窗行。MenuLevel 为亮度和音量区分真实百分数、手动组合和读数缺失。
 * [POS]: 菜单栏只构建当前需要的控件，窗口与菜单仍共用 Workspace 的写入和撤回逻辑。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit

@MainActor
enum MenuControls {
    static let width: CGFloat = 324

    static func row(_ items: NSView...) -> NSStackView {
        let row = NSStackView(views: items)
        row.orientation = .horizontal
        row.alignment = .centerY
        row.distribution = .fill
        row.spacing = 8
        row.widthAnchor.constraint(equalToConstant: width).isActive = true
        return row
    }

    static func label(_ title: String, small: Bool = false) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.lineBreakMode = .byTruncatingTail
        if small {
            label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            label.textColor = .secondaryLabelColor
        }
        return label
    }

    static func icon(_ symbol: String, _ title: String, _ target: AnyObject, _ action: Selector) -> NSButton {
        let button = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: title) ?? NSImage(),
                              target: target, action: action)
        button.isBordered = false
        button.widthAnchor.constraint(equalToConstant: 22).isActive = true
        button.setAccessibilityLabel(title)
        button.toolTip = title
        return button
    }

    static func separator() -> NSBox {
        let line = NSBox()
        line.boxType = .separator
        line.widthAnchor.constraint(equalToConstant: width).isActive = true
        return line
    }

    static func picker(_ title: String, target: AnyObject, action: Selector) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.setAccessibilityLabel(title)
        button.target = target
        button.action = action
        button.setContentHuggingPriority(.defaultLow, for: .horizontal)
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return button
    }
}

@MainActor
final class MenuLevel {
    let slider = NSSlider(value: 0, minValue: 0, maxValue: 1, target: nil, action: nil)
    let row: NSStackView
    private let value = MenuControls.label("")
    private let unavailable = MenuControls.label("", small: true)

    init(_ name: String, leading: NSView? = nil) {
        slider.setAccessibilityLabel(name)
        slider.setContentHuggingPriority(.defaultLow, for: .horizontal)
        value.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        value.alignment = .right
        value.widthAnchor.constraint(equalToConstant: 44).isActive = true
        unavailable.alignment = .right
        unavailable.setContentHuggingPriority(.defaultLow, for: .horizontal)
        row = MenuControls.row(leading ?? MenuControls.label(name), slider, value, unavailable)
    }

    func display(_ level: Double?, writable: Bool = true, missing: String = "未返回读数") {
        slider.setAccessibilityValueDescription(nil)
        slider.isEnabled = writable && level != nil
        slider.isHidden = level == nil
        value.isHidden = level == nil
        unavailable.isHidden = level != nil
        if let level {
            slider.doubleValue = level
            value.stringValue = "\(Int((level * 100).rounded()))%"
        } else {
            unavailable.stringValue = missing
        }
    }

    func showManualLevel(at position: Double = 0, description: String = "已单独调节，移动滑块同步音量") {
        slider.isEnabled = true
        slider.isHidden = false
        slider.doubleValue = position
        slider.setAccessibilityValueDescription(description)
        unavailable.isHidden = true
        value.isHidden = false
        value.stringValue = "手动"
    }
}
