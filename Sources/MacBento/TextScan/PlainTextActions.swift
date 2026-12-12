/**
 * [INPUT]: 用户输入的纯文本和选定的转换。按字符识别 Unicode 换行，保留原始行尾。
 * [OUTPUT]: PlainTextActions 生成原文统计、结果和结果统计。PlainTextDraft 只接收当前输入的预览。
 * [POS]: TextScan 的纯文本运算层。长文交给页面内的独立任务。剪贴板由调用者按需提供。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit

enum PlainTextAction: String, CaseIterable, Sendable {
    case plain = "清除格式"
    case trim = "去行首尾空格"
    case removeBlank = "删除空行"
    case unique = "逐行去重"
    case join = "合并断行"
    case upper = "转为大写"
    case lower = "转为小写"

    var hint: String {
        switch self {
        case .plain: "仅保留文字、空格和换行。"
        case .trim: "逐行去除两端的空白，保留行内空格。"
        case .removeBlank: "删除空行和只有空白的行。"
        case .unique: "按原顺序保留第一次出现的行，区分大小写和空格。"
        case .join: "合并为一行。中文直接连接，英文单词之间留一个空格。"
        case .upper: "转换有大小写之分的字母，保留换行。"
        case .lower: "转换有大小写之分的字母，保留换行。"
        }
    }
}

struct PlainTextCounts: Equatable, Sendable {
    var characters = 0
    var lines = 0

    // MARK: - 表情和组合字符各算一个字。CRLF 算一次换行，行末不另算空行。
    static func count(_ text: String) throws -> Self {
        var counts = Self()
        var startsLine = true
        for (index, character) in text.enumerated() {
            if index.isMultiple(of: 4096) { try Task.checkCancellation() }
            if startsLine { counts.lines += 1 }
            startsLine = character.isNewline
            if !character.isWhitespace { counts.characters += 1 }
        }
        return counts
    }
}

struct PlainTextPreview: Sendable {
    let text: String
    let before: PlainTextCounts
    let after: PlainTextCounts

    static let empty = Self(text: "", before: .init(), after: .init())
}

actor PlainTextActions {
    func preview(_ source: String, using action: PlainTextAction) throws -> PlainTextPreview {
        try Task.checkCancellation()
        let before = try PlainTextCounts.count(source)
        let output: String
        switch action {
        case .plain:
            return PlainTextPreview(text: source, before: before, after: before)
        case .upper: output = source.uppercased()
        case .lower: output = source.lowercased()
        default: output = try convertLines(source, using: action)
        }
        try Task.checkCancellation()
        return PlainTextPreview(text: output, before: before, after: try PlainTextCounts.count(output))
    }

    // MARK: - 每次只借用原文的一行。仅去重时保存已见的切片，不构造整篇行数组。
    private func convertLines(_ source: String, using action: PlainTextAction) throws -> String {
        var seen = Set<Substring>()
        var output = ""
        var pendingBreak: Character?

        func appendLine(_ input: Substring, ending: Character?) {
            var line = input
            if action == .trim || action == .join {
                while line.first?.isWhitespace == true { line.removeFirst() }
                while line.last?.isWhitespace == true { line.removeLast() }
            }
            if action == .removeBlank && line.allSatisfy(\.isWhitespace) { return }
            if action == .unique && !seen.insert(line).inserted { return }
            if action == .join {
                guard let first = line.first else { return }
                if let last = output.last, last.isASCII, first.isASCII,
                   !"([{".contains(last), !",.;:!?)]}".contains(first) { output.append(" ") }
            } else {
                if let pendingBreak { output.append(pendingBreak) }
                pendingBreak = ending
            }
            output.append(contentsOf: line)
        }

        var start = source.startIndex
        for (offset, index) in source.indices.enumerated() {
            if offset.isMultiple(of: 4096) { try Task.checkCancellation() }
            let character = source[index]
            if character.isNewline {
                appendLine(source[start..<index], ending: character)
                start = source.index(after: index)
            }
        }
        if start < source.endIndex {
            appendLine(source[start...], ending: nil)
        } else if let pendingBreak {
            output.append(pendingBreak)
        }
        return output
    }
}

// MARK: - 编辑立即作废旧预览。粘贴失败不覆盖原文，复制只交付已完成的纯文本。
struct PlainTextDraft {
    var source = "" { didSet { invalidate() } }
    var action = PlainTextAction.plain { didSet { invalidate() } }
    private(set) var revision: UInt = 0
    private(set) var preview: PlainTextPreview? = .empty
    private(set) var error: String?
    private(set) var copied = false

    private mutating func invalidate() {
        revision &+= 1
        preview = source.isEmpty ? .empty : nil
        copied = false
        error = nil
    }

    mutating func accept(_ result: PlainTextPreview, revision: UInt) {
        if self.revision == revision { preview = result }
    }

    mutating func paste(_ read: (NSPasteboard.PasteboardType) -> String?) {
        guard let value = read(.string), !value.isEmpty else {
            error = "剪贴板中没有可用的纯文本。"
            copied = false
            return
        }
        source = value
    }

    mutating func copy(_ write: (String, NSPasteboard.PasteboardType) -> Bool) {
        guard let preview, !preview.text.isEmpty else { return }
        copied = write(preview.text, .string)
        error = copied ? nil : "无法写入剪贴板。"
    }
}
