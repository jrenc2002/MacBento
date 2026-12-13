/**
 * [INPUT]: 接收所选整屏浮窗的路由、画面和独立的 StreamRecordEditor。
 * [OUTPUT]: StreamSetupControls 保存、替换、删除方案。StreamSetupRow 显示采集选项并提供手动重开入口。
 * [POS]: 仅挂载于串流页。读取方案不检查授权或枚举来源。切换输出时丢弃未确认写入。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
struct StreamSetupControls: View {
    @ObservedObject var session: StreamSession
    let reopen: (StreamSetup) -> Void
    @StateObject private var editor = StreamRecordEditor<StreamSetup>()

    private var selection: Binding<String> {
        Binding(get: { editor.selected ?? editor.records.first?.id ?? "" }, set: { editor.selected = $0 })
    }

    private var output: StreamRoute? {
        session.routes.entries.first { $0.id == session.editing && StreamSetup.source(of: $0) != nil }
    }

    var body: some View {
        if !editor.records.isEmpty || output != nil || editor.warning != nil {
            Section("画中画方案") {
                if !editor.records.isEmpty {
                    StreamSetupRow(records: editor.records, selection: selection, reopen: reopen) {
                        editor.pending = .remove($0)
                    }
                }
                if let output {
                    HStack {
                        TextField("画中画方案名称", text: $editor.name)
                        Button("保存方案") {
                            guard session.isEditing(output.id) else { return }
                            editor.requestSave(output: output.id) {
                                try StreamSetup(name: editor.name, route: output, style: session.style)
                            }
                        }
                        .disabled(editor.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    .disabled(editor.unreadable)
                    Text("保存“\(output.title)”的原屏标识、采集选项和画面预设。省略色表、浮窗设置和画面帧。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let warning = editor.warning {
                    HStack {
                        Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                        if editor.unreadable { Button("重新读取") { editor.load() } }
                    }
                }
            }
            .disabled(session.busy)
            .onChange(of: session.editing) { _, _ in
                editor.pending = nil
                editor.name = ""
            }
            .streamConfirmation("确认更改画中画方案？", editor: editor) {
                editor.confirm($0, isCurrent: session.isEditing)
            }
        }
    }
}

struct StreamSetupRow: View {
    let records: [StreamSetup]
    @Binding var selection: String
    let reopen: (StreamSetup) -> Void
    let remove: (StreamSetup) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            let current = records.first { $0.id == selection }
            HStack {
                Picker("方案", selection: $selection) {
                    ForEach(records) { record in Text(verbatim: record.name).tag(record.id) }
                }
                Button("打开画中画", systemImage: "pip.enter") {
                    if let current { reopen(current) }
                }
                .disabled(current == nil)
                Button("删除方案", systemImage: "trash", role: .destructive) {
                    if let current { remove(current) }
                }
                .labelStyle(.iconOnly)
                .disabled(current == nil)
            }
            if let current {
                let size = current.maxSide == 0 ? "原始像素" : "长边 \(current.maxSide) 像素"
                let pointer = current.cursor ? "显示指针" : "隐藏指针"
                Text("原屏 · \(current.fps) 帧/秒 · \(size) · \(pointer)")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
