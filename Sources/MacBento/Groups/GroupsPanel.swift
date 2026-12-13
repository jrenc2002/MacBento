/**
 * [INPUT]: Workspace 提供当前设备和已保存的组。编辑器只修改草稿。
 * [OUTPUT]: GroupsPanel 显示组状态与尺寸试用。GroupRouteEditor 在组默认来源之上配置各项名单、变化量和主屏条件。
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
        let displays = GroupDisplays(workspace.screens)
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
                            let active = group.active(online: displays.online, primary: displays.primary)
                            Text(group.enabled ? (active ? "同步中" : "等待条件满足") : "已停用")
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
                Text("在概览、菜单栏、色彩或硬件页调节时，所选接收屏幕跟随变化。硬件按各屏量程换算百分比。")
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
        let displays = GroupDisplays(workspace.screens)
        VStack(spacing: 0) {
            Form {
                TextField("组名称", text: $draft.name)
                Section("成员") {
                    ForEach(available.keys.sorted(), id: \.self) { id in
                        let name = available[id] ?? id
                        Toggle(displays.label(name, uuid: id), isOn: Binding(
                            get: { draft.members[id] != nil },
                            set: { draft.setMember(id, name: $0 ? name : nil) }))
                            .disabled(draft.members[id] == nil && !displays.online.contains(id))
                    }
                }
                Section("同步条件") {
                    Picker("默认来源", selection: $draft.source) {
                        Text("任意成员").tag(String?.none)
                        ForEach(draft.members.keys.sorted(), id: \.self) { id in
                            Text(displays.label(available[id] ?? id, uuid: id)).tag(Optional(id))
                        }
                    }
                    Toggle("仅所有成员都在线时同步", isOn: $draft.requireAll)
                }
                Section {
                    ForEach(DisplayGroup.Control.allCases, id: \.self) { control in
                        GroupRouteEditor(draft: $draft, control: control, displays: displays)
                    }
                } header: {
                    Text("同步项目")
                } footer: {
                    Text("默认由指定来源同步到其他成员。自定名单只同步勾选的屏幕，新增成员需另行勾选。")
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

struct GroupRouteEditor: View {
    @Binding var draft: DisplayGroup
    let control: DisplayGroup.Control
    let displays: GroupDisplays

    private var custom: Binding<Bool> {
        Binding(get: { draft[route: control] != nil }, set: {
            draft[route: control] = $0 ? draft.defaultRoute : nil
        })
    }

    private var rule: Binding<DisplayGroup.Route> {
        Binding(get: { draft[route: control] ?? draft.defaultRoute }, set: { draft[route: control] = $0 })
    }

    private func includes<T>(_ item: T, in values: Binding<Set<T>>) -> Binding<Bool> {
        Binding(get: { values.wrappedValue.contains(item) }, set: {
            if $0 { values.wrappedValue.insert(item) } else { values.wrappedValue.remove(item) }
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Toggle(control.title, isOn: includes(control, in: $draft.controls))
                Spacer()
                if draft.controls.contains(control) {
                    Toggle("自定名单", isOn: custom)
                }
            }
            if control.supportsDelta, draft.controls.contains(control) {
                Toggle("同步变化量", isOn: $draft[delta: control])
                if draft[delta: control] {
                    Text("来源增加 10 个百分点，接收屏也增加 10 个百分点，直到达到上限。与同值同步重叠时，以同值为准。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if draft.controls.contains(control), let selection = draft[route: control] {
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                    GridRow {
                        Text("成员").frame(maxWidth: .infinity, alignment: .leading)
                        Text("来源").gridColumnAlignment(.center)
                        Text("接收").gridColumnAlignment(.center)
                    }.font(.caption).foregroundStyle(.secondary)
                    ForEach(draft.members.keys.sorted(), id: \.self) { id in
                        let label = displays.label(draft.members[id] ?? id, uuid: id)
                        GridRow {
                            Text(label).lineLimit(1).truncationMode(.middle)
                            Toggle("允许\(label)发起同步", isOn: includes(id, in: rule.sources)).labelsHidden()
                            Toggle("允许\(label)接收同步", isOn: includes(id, in: rule.receivers)).labelsHidden()
                        }
                    }
                }
                Toggle("仅允许主屏发起同步", isOn: rule.primaryOnly)
                if !selection.hasPair {
                    Text("此项暂停同步。请选择不同的来源屏幕和接收屏幕。")
                        .font(.caption).foregroundStyle(.secondary)
                } else if selection.primaryOnly, displays.primary.map(selection.sources.contains) != true {
                    Text("等待所选来源成为主屏。").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .toggleStyle(.checkbox)
    }
}
