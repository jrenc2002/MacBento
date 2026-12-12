/**
 * [INPUT]: 绑定 StreamSession 已选输出与本地 StreamPresetStore，只接收用户填写的名称
 * [OUTPUT]: StreamPresetControls 提供保存、套用、确认替换和确认删除
 * [POS]: 仅挂载于已打开的输出。切换输出时丢弃未确认操作，预设不触发读取来源或采集
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
struct StreamPresetControls: View {
    private enum Confirmation {
        case replace(StreamPreset, with: StreamPreset)
        case remove(StreamPreset)
    }

    @ObservedObject var session: StreamSession
    let output: UUID
    private let store = StreamPresetStore()
    @State private var presets: [StreamPreset] = []
    @State private var name = ""
    @State private var selected: String?
    @State private var pending: Confirmation?
    @State private var warning: String?
    @State private var unreadable = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("画面预设名称", text: $name)
                Button("保存当前画面设置") { requestSave() }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .disabled(unreadable)
            if !presets.isEmpty {
                HStack {
                    Picker("画面预设", selection: $selected) {
                        Text("选择预设").tag(String?.none)
                        ForEach(presets) { preset in
                            Text(verbatim: preset.name).tag(Optional(preset.id))
                        }
                    }
                    let current = presets.first { $0.id == selected }
                    Button("套用") {
                        if let current { perform { try session.apply(current, to: output) } }
                    }
                    .disabled(current == nil)
                    Button("删除预设", systemImage: "trash", role: .destructive) {
                        if let current { pending = .remove(current) }
                    }
                    .labelStyle(.iconOnly)
                    .disabled(current == nil)
                }
            }
            if let warning {
                HStack {
                    Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    if unreadable { Button("重新读取") { load() } }
                }
            }
            Text("仅保存裁剪、缩放、对齐、旋转、翻转和视频滤镜。套用时保留来源、色表和浮窗设置。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear { load() }
        .confirmationDialog("确认更改画面预设？", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        ), titleVisibility: .visible, presenting: pending) { action in
            switch action {
            case let .replace(existing, candidate):
                Button("替换“\(existing.name)”", role: .destructive) {
                    perform { try save(candidate, replacing: existing) }
                }
            case let .remove(preset):
                Button("删除“\(preset.name)”", role: .destructive) {
                    perform {
                        presets = try store.remove(preset)
                        selected = nil
                    }
                }
            }
            Button("取消", role: .cancel) {}
        }
    }

    private func requestSave() {
        perform {
            let candidate = try session.preset(named: name, for: output)
            if let existing = presets.first(where: { $0.id == candidate.id }) {
                pending = .replace(existing, with: candidate)
            } else {
                try save(candidate, replacing: nil)
            }
        }
    }

    private func save(_ candidate: StreamPreset, replacing existing: StreamPreset?) throws {
        presets = try store.save(candidate, replacing: existing)
        selected = candidate.id
        name = ""
    }

    private func load() {
        do {
            presets = try store.read()
            if !presets.contains(where: { $0.id == selected }) { selected = nil }
            unreadable = false
            warning = nil
        } catch {
            presets = []
            selected = nil
            unreadable = true
            warning = error.localizedDescription
        }
    }

    private func perform(_ action: () throws -> Void) {
        guard session.isEditing(output) else { return }
        warning = nil
        do {
            try action()
        } catch {
            load()
            if !unreadable { warning = error.localizedDescription }
        }
    }
}
