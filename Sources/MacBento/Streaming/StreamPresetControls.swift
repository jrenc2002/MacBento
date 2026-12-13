/**
 * [INPUT]: 绑定 StreamSession 已选输出与独立的 StreamRecordEditor，只接收用户填写的名称
 * [OUTPUT]: StreamPresetControls 提供保存、套用、确认替换和确认删除
 * [POS]: 仅挂载于已打开的输出。切换输出时丢弃未确认操作，预设不触发读取来源或采集
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
struct StreamPresetControls: View {
    @ObservedObject var session: StreamSession
    let output: UUID
    @StateObject private var editor = StreamRecordEditor<StreamPreset>()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("画面预设名称", text: $editor.name)
                Button("保存当前画面设置") {
                    editor.requestSave(output: output) { try session.preset(named: editor.name, for: output) }
                }
                .disabled(editor.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .disabled(editor.unreadable)
            if !editor.records.isEmpty {
                HStack {
                    Picker("画面预设", selection: $editor.selected) {
                        Text("选择预设").tag(String?.none)
                        ForEach(editor.records) { preset in
                            Text(verbatim: preset.name).tag(Optional(preset.id))
                        }
                    }
                    let current = editor.records.first { $0.id == editor.selected }
                    Button("套用") {
                        if let current { editor.perform { try session.apply(current, to: output) } }
                    }
                    .disabled(current == nil)
                    Button("删除预设", systemImage: "trash", role: .destructive) {
                        if let current { editor.pending = .remove(current) }
                    }
                    .labelStyle(.iconOnly)
                    .disabled(current == nil)
                }
            }
            if let warning = editor.warning {
                HStack {
                    Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    if editor.unreadable { Button("重新读取") { editor.load() } }
                }
            }
            Text("仅保存裁剪、缩放、对齐、旋转、翻转和视频滤镜。套用时保留来源、色表和浮窗设置。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .streamConfirmation("确认更改画面预设？", editor: editor) {
            if session.isEditing(output) { editor.confirm($0, isCurrent: session.isEditing) }
        }
    }
}
