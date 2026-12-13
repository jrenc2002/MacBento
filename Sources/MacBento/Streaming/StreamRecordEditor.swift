/**
 * [INPUT]: 接收独立的 StreamRecordStore 和用户正在编辑的输出编号。
 * [OUTPUT]: StreamRecordEditor 为预设和方案共用读写、确认与冲突提示。每个页面独立持有草稿。
 * [POS]: SwiftUI 挂载时才读取，不持有窗口或会话。覆盖前复核原输出，删除前复核原记录。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
final class StreamRecordEditor<Record: StreamRecord>: ObservableObject {
    enum Confirmation {
        case replace(Record, with: Record, output: UUID)
        case remove(Record)
    }

    private let store: StreamRecordStore<Record>
    @Published private(set) var records: [Record] = []
    @Published private(set) var warning: String?
    @Published private(set) var unreadable = false
    @Published var name = ""
    @Published var selected: String?
    @Published var pending: Confirmation?

    init(store: StreamRecordStore<Record> = .init()) {
        self.store = store
        load()
    }

    func load() {
        do {
            records = try store.read()
            if !records.contains(where: { $0.id == selected }) { selected = nil }
            unreadable = false
            warning = nil
        } catch {
            records = []
            selected = nil
            unreadable = true
            warning = error.localizedDescription
        }
    }

    func requestSave(output: UUID, make: () throws -> Record) {
        perform {
            let record = try make()
            if let existing = records.first(where: { $0.id == record.id }) {
                pending = .replace(existing, with: record, output: output)
            } else {
                try save(record, replacing: nil)
            }
        }
    }

    func confirm(_ action: Confirmation, isCurrent: (UUID) -> Bool) {
        perform {
            switch action {
            case let .replace(existing, candidate, id):
                if isCurrent(id) { try save(candidate, replacing: existing) }
            case let .remove(record):
                records = try store.remove(record)
                selected = nil
            }
        }
    }

    private func save(_ record: Record, replacing old: Record?) throws {
        records = try store.save(record, replacing: old)
        selected = record.id
        name = ""
    }

    func perform(_ action: () throws -> Void) {
        warning = nil
        do { try action() }
        catch {
            load()
            if !unreadable { warning = error.localizedDescription }
        }
    }
}

extension View {
    @MainActor
    func streamConfirmation<Record>(_ title: String, editor: StreamRecordEditor<Record>,
                                    confirm: @escaping (StreamRecordEditor<Record>.Confirmation) -> Void) -> some View {
        confirmationDialog(title, isPresented: Binding(
            get: { editor.pending != nil }, set: { if !$0 { editor.pending = nil } }
        ), titleVisibility: .visible, presenting: editor.pending) { action in
            switch action {
            case let .replace(existing, _, _):
                Button("替换“\(existing.name)”", role: .destructive) { confirm(action) }
            case let .remove(record):
                Button("删除“\(record.name)”", role: .destructive) { confirm(action) }
            }
            Button("取消", role: .cancel) {}
        }
    }
}
