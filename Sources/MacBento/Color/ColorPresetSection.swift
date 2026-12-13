/**
 * [INPUT]: ColorPanel 提供当页屏幕编号和 UUID。ColorPresetStore 按屏存取。ColorController 核验独立桌面并写入会话。
 * [OUTPUT]: ColorPresetSection 展示命名预设，支持保存、改名、替换、删除、单屏应用和撤销。
 * [POS]: Color 的单屏入口。切换屏幕后销毁编辑草稿。仅应用按钮和撤销按钮会改动画面。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
struct ColorPresetSection: View {
    private enum Confirmation {
        case replace(ColorPreset, with: ColorPreset)
        case remove(ColorPreset)
    }

    private let displayID: CGDirectDisplayID
    private let store: ColorPresetStore
    @ObservedObject private var controller = ColorController.shared
    @State private var records = [ColorPreset]()
    @State private var name = ""
    @State private var editing: ColorPreset?
    @State private var pending: Confirmation?
    @State private var issue: String?
    @State private var unreadable = false
    @FocusState private var focused: Bool

    init(displayID: CGDirectDisplayID, displayUUID: String, defaults: UserDefaults = .standard) {
        self.displayID = displayID
        store = ColorPresetStore(displayUUID: displayUUID, defaults: defaults)
    }

    var body: some View {
        Section {
            HStack {
                TextField(editing == nil ? "预设名称" : "新名称", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .onSubmit { save() }
                if editing != nil {
                    Button("取消") { finishEditing() }
                }
                Button(editing == nil ? "保存当前参数" : "确认改名") { save() }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .disabled(unreadable)
            ForEach(records.prefix(3)) { record in row(record) }
            if records.count > 3 {
                DisclosureGroup("其余 \(records.count - 3) 条预设") {
                    ForEach(records.dropFirst(3)) { record in row(record) }
                }
            }
            if controller.canUndoPreset(for: displayID) {
                Button("撤销上次应用", systemImage: "arrow.uturn.backward") {
                    perform { try change(.undo) }
                }
            }
            if let issue {
                HStack {
                    Label(issue, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    if unreadable { Button("重新读取") { load() } }
                }
            }
        } header: {
            Text("此屏幕的色彩预设")
        } footer: {
            Text(controller.isSuspended(for: displayID)
                 ? "调色已暂停。应用预设时，软件调光立即生效。其余参数在继续调色后生效。"
                 : "只保存此屏幕的软件调光和调色参数。应用时不联动其他屏幕，不切换 ICC。")
        }
        .onAppear { load() }
        .confirmationDialog("确认更改此屏幕的色彩预设？", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        ), titleVisibility: .visible, presenting: pending) { action in
            switch action {
            case let .replace(previous, candidate):
                Button("替换“\(previous.name)”", role: .destructive) {
                    perform {
                        records = try store.save(candidate, replacing: previous)
                        finishEditing()
                    }
                }
            case .remove(let record):
                Button("删除“\(record.name)”", role: .destructive) {
                    perform {
                        records = try store.remove(record)
                        if editing == record { finishEditing() }
                    }
                }
            }
            Button("取消", role: .cancel) {}
        }
    }

    private func row(_ record: ColorPreset) -> some View {
        let values = record.values
        let matches = values.brightness == controller.brightness(for: displayID)
            && values.tone == controller.settings(for: displayID)
        return HStack {
            Image(systemName: "slider.horizontal.3").foregroundStyle(.secondary)
            Text(verbatim: record.name).lineLimit(1).truncationMode(.middle)
            Spacer()
            Text("调光 \(Int((values.brightness * 100).rounded()))% · 对比度 \(Int((values.tone.contrast * 100).rounded()))%")
                .monospacedDigit().foregroundStyle(.secondary).fixedSize()
            Button(matches ? "当前参数" : "应用") {
                perform {
                    guard try store.read().contains(record) else { throw ColorPresetIssue.changed }
                    try change(.apply(record.values))
                }
            }
            .disabled(matches)
            Menu {
                Button("改名…") {
                    editing = record
                    name = record.name
                    focused = true
                }
                Button("删除…", role: .destructive) { pending = .remove(record) }
            } label: {
                Label("编辑“\(record.name)”", systemImage: "ellipsis.circle")
                    .labelStyle(.iconOnly)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
    }

    private func change(_ action: ColorPresetChange.Action) throws {
        try controller.changePreset(action, for: displayID, uuid: store.displayUUID)
    }

    private func save() {
        perform {
            if let editing {
                let renamed = try ColorPreset(name: name, values: editing.values)
                records = try store.save(renamed, replacing: editing)
            } else {
                let values = try controller.presetValues(for: displayID, uuid: store.displayUUID)
                let candidate = try ColorPreset(name: name, values: values)
                if let previous = records.first(where: { $0.id == candidate.id }) {
                    pending = .replace(previous, with: candidate)
                    return
                }
                records = try store.save(candidate)
            }
            finishEditing()
        }
    }

    private func finishEditing() {
        editing = nil
        name = ""
        focused = false
    }

    private func load() {
        do {
            records = try store.read()
            unreadable = false
            issue = nil
        } catch {
            records = []
            unreadable = true
            issue = error.localizedDescription
        }
    }

    private func perform(_ action: () throws -> Void) {
        issue = nil
        do {
            try action()
        } catch {
            load()
            if let editing, !records.contains(editing) { finishEditing() }
            if !unreadable { issue = error.localizedDescription }
        }
    }
}
