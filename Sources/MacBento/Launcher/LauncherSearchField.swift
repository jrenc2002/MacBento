/**
 * [INPUT]: NSSearchField 提供应用搜索词、算式、单位或时间换算。启动页决定回车时打开应用或复制结果。
 * [OUTPUT]: LauncherSearchField 将方向键和回车交给启动页，保留输入法组字和系统编辑命令。
 * [POS]: 搜索框局部的按键边界。无需监听全局按键或申请辅助功能权限。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct LauncherSearchField: NSViewRepresentable {
    @Binding var query: String
    let move: (Int) -> Void
    let submit: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = "搜索应用、拼音、算式、单位或时间戳"
        field.controlSize = .large
        field.font = .systemFont(ofSize: 15)
        field.delegate = context.coordinator
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        DispatchQueue.main.async { [weak field] in
            if let field { field.window?.makeFirstResponder(field) }
        }
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        context.coordinator.owner = self
        if field.stringValue != query, (field.currentEditor() as? NSTextView)?.hasMarkedText() != true {
            field.stringValue = query
        }
    }

    @MainActor final class Coordinator: NSObject, NSSearchFieldDelegate {
        var owner: LauncherSearchField
        init(_ owner: LauncherSearchField) { self.owner = owner }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSSearchField,
                  (field.currentEditor() as? NSTextView)?.hasMarkedText() != true else { return }
            owner.query = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard !textView.hasMarkedText() else { return false }
            switch selector {
            case #selector(NSResponder.moveUp(_:)): owner.move(-1)
            case #selector(NSResponder.moveDown(_:)): owner.move(1)
            case #selector(NSResponder.insertNewline(_:)): owner.submit()
            default: return false
            }
            return true
        }
    }
}
