/**
 * [INPUT]: 接收纯文本与操作。JSONText 保留 JSON 词法。Foundation 按 UTF-8 转换 URL 组件与 Base64。
 * [OUTPUT]: PlainTextActions 生成前后统计与预览。PlainTextDraft 仅接收当前版本的结果或错误。
 * [POS]: 页面独占后台任务。新编解码限制输入和输出大小。只在预览成功后允许复制。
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
    case jsonPretty = "格式化"
    case jsonCompact = "压缩"
    case jsonCheck = "校验"
    case urlEncode = "编码组件"
    case urlDecode = "解码组件"
    case base64Encode = "编码"
    case base64Decode = "解码"

    enum Group: String, CaseIterable {
        case text = "文本"
        case json = "JSON"
        case url = "URL"
        case base64 = "Base64"

        var actions: [PlainTextAction] { PlainTextAction.allCases.filter { $0.group == self } }
    }

    var group: Group {
        switch self {
        case .jsonPretty, .jsonCompact, .jsonCheck: .json
        case .urlEncode, .urlDecode: .url
        case .base64Encode, .base64Decode: .base64
        default: .text
        }
    }

    var hint: String {
        switch self {
        case .plain: "仅保留文字、空格和换行。"
        case .trim: "逐行去除两端的空白，保留行内空格。"
        case .removeBlank: "删除空行和只有空白的行。"
        case .unique: "按原顺序保留第一次出现的行，区分大小写和空格。"
        case .join: "合并为一行。中文直接连接，英文单词之间留一个空格。"
        case .upper: "转换有大小写之分的字母，保留换行。"
        case .lower: "转换有大小写之分的字母，保留换行。"
        case .jsonPretty: "每层缩进两格。保留键顺序、同名键、数字与转义写法。"
        case .jsonCompact: "仅删除字符串之外的空白，保留同名键和数字原貌。"
        case .jsonCheck: "检查 JSON 语法。通过后可复制原文。允许同名键。"
        case .urlEncode: "按 UTF-8 编码单个组件。空格转为 %20，斜杠转为 %2F。"
        case .urlDecode: "还原百分号编码的 UTF-8 文字。加号保持原样。"
        case .base64Encode: "将 UTF-8 文本转为标准 Base64。编码不能保护隐私。"
        case .base64Decode: "将标准 Base64 还原为 UTF-8 文字。请勿省略末尾的填充符。"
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

struct PlainTextIssue: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

actor PlainTextActions {
    static func checkSize(_ text: String) throws {
        guard text.utf8.count <= 1_048_576 else { throw PlainTextIssue("原文和结果各自的上限为 1 MiB。") }
    }

    func preview(_ source: String, using action: PlainTextAction) throws -> PlainTextPreview {
        try Task.checkCancellation()
        if action.group != .text { try Self.checkSize(source) }
        let before = try PlainTextCounts.count(source)
        let output: String
        switch action {
        case .plain:
            return PlainTextPreview(text: source, before: before, after: before)
        case .upper: output = source.uppercased()
        case .lower: output = source.lowercased()
        case .trim, .removeBlank, .unique, .join: output = try convertLines(source, using: action)
        case .jsonPretty, .jsonCompact, .jsonCheck:
            var json = JSONText(source, action: action)
            output = try json.render()
        case .urlEncode:
            let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
            guard let value = source.addingPercentEncoding(withAllowedCharacters: safe) else {
                throw PlainTextIssue("无法为这段文字生成 URL 编码。")
            }
            output = value
        case .urlDecode:
            guard let text = source.removingPercentEncoding else {
                throw PlainTextIssue("请检查百分号后两位十六进制数与 UTF-8 编码。")
            }
            output = text
        case .base64Encode: output = Data(source.utf8).base64EncodedString()
        case .base64Decode:
            guard let data = Data(base64Encoded: source), data.base64EncodedString() == source else {
                throw PlainTextIssue("请检查 Base64 字符和末尾的填充符，移除空白与换行。")
            }
            guard let text = String(data: data, encoding: .utf8) else {
                throw PlainTextIssue("解码结果不是 UTF-8 文字。")
            }
            output = text
        }
        try Task.checkCancellation()
        if action.group != .text { try Self.checkSize(output) }
        if action == .jsonCheck { return PlainTextPreview(text: source, before: before, after: before) }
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

    mutating func reject(_ message: String, revision: UInt) {
        guard self.revision == revision else { return }
        preview = nil
        error = message
        copied = false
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
