/**
 * [INPUT]: 手填原文或用户粘贴的纯文本。PlainTextActions 在后台生成预览和两组统计。
 * [OUTPUT]: PlainTextPanel 分开展示原文与只读预览。只在用户点击时复制转换后的纯文本。
 * [POS]: TextScan 的纯文本页面。编辑时取消旧任务。离开页面后清空原文与预览，不保存历史。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import SwiftUI

@MainActor
struct PlainTextPanel: View {
    @State private var draft = PlainTextDraft()
    @State private var worker = PlainTextActions()

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                Label("纯文本工具", systemImage: "textformat").font(.headline)
                Spacer()
                Picker("操作", selection: $draft.action) {
                    ForEach(PlainTextAction.allCases, id: \.self) { action in
                        Text(action.rawValue).tag(action)
                    }
                }.labelsHidden().frame(width: 155)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .toolSurface(radius: 17)

            Text(draft.action.hint)
                .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)

            area("原文", counts: draft.preview?.before) {
                Button("清空") { draft.source = "" }.disabled(draft.source.isEmpty)
                Button("粘贴", systemImage: "doc.on.clipboard") {
                    draft.paste { NSPasteboard.general.string(forType: $0) }
                }
                .help("用剪贴板的纯文本替换原文")
            } content: {
                TextEditor(text: $draft.source)
                    .accessibilityLabel("编辑原文")
                    .autocorrectionDisabled()
                    .font(.body).scrollContentBackground(.hidden).padding(10)
                    .overlay(alignment: .topLeading) {
                        if draft.source.isEmpty {
                            Text("在这里输入文字，或点击粘贴。").foregroundStyle(.tertiary)
                                .padding(.horizontal, 15).padding(.vertical, 10)
                                .allowsHitTesting(false)
                        }
                    }
            }

            area("预览", counts: draft.preview?.after) {
                Button(draft.copied ? "已复制" : "复制纯文本", systemImage: draft.copied ? "checkmark" : "doc.on.doc") {
                    draft.copy { text, type in
                        let board = NSPasteboard.general
                        board.clearContents()
                        return board.setString(text, forType: type)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(draft.preview?.text.isEmpty != false)
            } content: {
                if let preview = draft.preview {
                    if preview.text.isEmpty {
                        Text(draft.source.isEmpty ? "转换结果会显示在这里。" : "转换后内容为空。")
                            .foregroundStyle(.secondary)
                    } else {
                        PlainTextOutput(text: preview.text).accessibilityLabel("转换结果")
                    }
                } else {
                    ProgressView("正在生成预览…").controlSize(.small)
                }
            }

            if let error = draft.error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange).frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Label("字数不计空白。离开页面后清空原文和预览。", systemImage: "lock")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(22)
        .background(Color(nsColor: .windowBackgroundColor))
        .task(id: draft.revision) {
            guard !draft.source.isEmpty else { return }
            let revision = draft.revision
            do {
                // 连续输入时只转换停顿后的版本。
                try await Task.sleep(for: .milliseconds(150))
                let result = try await worker.preview(draft.source, using: draft.action)
                try Task.checkCancellation()
                draft.accept(result, revision: revision)
            } catch {
                // 等待与转换仅在任务取消时抛出错误，旧任务不再回写。
                return
            }
        }
        .onDisappear { draft = PlainTextDraft() }
    }

    private func area<Actions: View, Content: View>(
        _ title: String, counts: PlainTextCounts?,
        @ViewBuilder actions: () -> Actions, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(title).font(.headline)
                if let counts {
                    Text("\(counts.characters) 字 · \(counts.lines) 行")
                        .monospacedDigit().foregroundStyle(.secondary)
                        .help("按完整字符计数。末尾换行不额外增加一行。")
                }
                Spacer()
                actions()
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            Divider()
            content().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.1)))
    }
}

// MARK: - 借助系统文本视图按可见范围排版长文。用户可选中任意段落。
private struct PlainTextOutput: NSViewRepresentable {
    let text: String

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        if let editor = scroll.documentView as? NSTextView {
            editor.isRichText = false
            editor.isEditable = false
            editor.isSelectable = true
            editor.drawsBackground = false
            editor.font = .systemFont(ofSize: NSFont.systemFontSize)
            editor.textContainerInset = NSSize(width: 10, height: 10)
            editor.layoutManager?.allowsNonContiguousLayout = true
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let editor = scroll.documentView as? NSTextView, editor.string != text else { return }
        editor.string = text
        editor.scrollToBeginningOfDocument(nil)
    }
}
