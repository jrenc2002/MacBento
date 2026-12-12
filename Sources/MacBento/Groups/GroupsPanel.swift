/**
 * [INPUT]: Workspace 提供当前设备和已保存的组。编辑器只修改草稿。
 * [OUTPUT]: GroupsPanel 管理组的来源、在线条件及同步范围，也可在单屏试用相近的界面尺寸。
 * [POS]: 分组设置不立即写入硬件，只有调节控件或明确试用时才改显示值。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct GroupsPanel: View {
    @EnvironmentObject private var workspace: Workspace
    @State private var draft: DisplayGroup?
    @State private var referenceID: CGDirectDisplayID?
    @State private var deleting: DisplayGroup?

    var body: some View {
        Form {
            Section {
                HStack {
                    Label("显示器组", systemImage: "rectangle.connected.to.line.below")
                    Spacer()
                    Button("新建组…", systemImage: "plus") {
                        draft = DisplayGroup(name: "显示器组 \(workspace.groups.count + 1)")
                    }
                }
                ForEach($workspace.groups) { $group in
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Toggle(group.name, isOn: $group.enabled).toggleStyle(.switch)
                            Spacer()
                            let online = Set(workspace.screens.map(\.uuid))
                            Text(group.enabled ? (group.active(online: online) ? "同步中" : "等待连接") : "已停用")
                                .foregroundStyle(.secondary)
                            Button("编辑…") { draft = group }
                            Button("删除", systemImage: "trash", role: .destructive) { deleting = group }
                                .labelStyle(.iconOnly)
                        }
                        Text(group.members.values.sorted().joined(separator: "、")).font(.callout)
                        Text(DisplayGroup.Control.allCases.filter(group.controls.contains).map(\.title).joined(separator: "、"))
                            .font(.caption).foregroundStyle(.secondary)
                    }.padding(.vertical, 3)
                }
            } footer: {
                Text("在概览、菜单栏、色彩或硬件页调节时，同组显示器跟随变化。硬件按百分比同步。")
            }
            Section {
                if let reference = workspace.screens.first(where: { $0.id == referenceID }) ?? workspace.screens.first {
                    Picker("参照屏幕", selection: Binding(get: { reference.id }, set: { referenceID = $0 })) {
                        ForEach(workspace.screens) { display in Text(display.name).tag(display.id) }
                    }
                    ForEach(workspace.screens.filter { $0.id != reference.id }) { target in
                        LabeledContent(target.name) {
                            if let mode = workspace.matchMode(from: reference, to: target) {
                                Text(mode.title)
                                if mode == target.current {
                                    Text("已匹配").foregroundStyle(.secondary)
                                } else {
                                    Button("试用") { workspace.trial.preview(mode, on: target) }
                                }
                            } else { Text("未获得屏幕尺寸").foregroundStyle(.secondary) }
                        }
                    }
                }
                if workspace.screens.count < 2 { Text("连接第二块屏幕后可匹配界面大小。").foregroundStyle(.secondary) }
            } header: { Text("匹配界面大小") } footer: {
                Text("按屏幕物理宽度选择最接近的逻辑分辨率，保留目标屏的宽高比和 HiDPI 状态。")
            }
        }
        .formStyle(.grouped)
        .sheet(item: $draft) { group in GroupEditor(draft: group).environmentObject(workspace) }
        .confirmationDialog("删除该组？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            presenting: deleting) { group in
            Button("删除“\(group.name)”", role: .destructive) { workspace.groups.removeAll { $0.id == group.id } }
        }
    }
}

private struct GroupEditor: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var workspace: Workspace
    @State var draft: DisplayGroup

    private var available: [String: String] {
        var names = draft.members
        for screen in workspace.screens { names[screen.uuid] = screen.name }
        return names
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                TextField("组名称", text: $draft.name)
                Section("成员") {
                    ForEach(available.keys.sorted(), id: \.self) { id in
                        let name = available[id] ?? id
                        let online = workspace.screens.contains { $0.uuid == id }
                        Toggle(name + " · " + id.suffix(6) + (online ? "" : "（离线）"), isOn: Binding(
                            get: { draft.members[id] != nil },
                            set: { included in
                                draft.members[id] = included ? name : nil
                                if !included && draft.source == id { draft.source = nil }
                            }))
                    }
                }
                Section("同步条件") {
                    Picker("调节来源", selection: $draft.source) {
                        Text("任意成员").tag(String?.none)
                        ForEach(draft.members.keys.sorted(), id: \.self) { id in
                            Text((available[id] ?? id) + " · " + id.suffix(6)).tag(Optional(id))
                        }
                    }
                    Toggle("仅所有成员都在线时同步", isOn: $draft.requireAll)
                }
                Section("同步项目") {
                    ForEach(DisplayGroup.Control.allCases, id: \.self) { control in
                        Toggle(control.title, isOn: Binding(get: { draft.controls.contains(control) }, set: {
                            if $0 { draft.controls.insert(control) } else { draft.controls.remove(control) }
                        }))
                    }
                }
            }.formStyle(.grouped)
            HStack {
                if draft.members.count < 2 { Text("至少选择两块屏幕").foregroundStyle(.secondary) }
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    draft.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let i = workspace.groups.firstIndex(where: { $0.id == draft.id }) { workspace.groups[i] = draft }
                    else { workspace.groups.append(draft) }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(draft.members.count < 2 || draft.controls.isEmpty ||
                          draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }.padding()
        }.frame(width: 470, height: 555)
    }
}
