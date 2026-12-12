/**
 * [INPUT]: HardwarePanel 提供当前读数与按需读取的接口声明。InputPresetStore 按屏幕 UUID 保存设置。
 * [OUTPUT]: InputSourceSection 标明各列表的来源，确认切换后交给硬件页。InputPresetEditor 在本地草稿中编辑。
 * [POS]: 输入源的原生界面。仅在读取到当前输入源时挂载。编辑不发出设备指令，保存时核实原屏与原设置。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct InputSourceSection: View {
    let display: DisplayInfo
    let current: UInt16
    let reported: [UInt16]?
    let select: (InputPresets, InputPreset) -> Void
    @State private var settings: InputPresets?
    @State private var editing = false
    @State private var pending: InputPreset?
    @State private var warning: String?

    var body: some View {
        Section {
            LabeledContent("当前输入源", value: settings?.label(for: current) ?? DDCInput.name(current))
            if let settings {
                let choices = settings.choices(reported: reported)
                LabeledContent(settings.enabled ? "自定列表" : (hasReport ? "显示器报告的接口" : "手动切换")) {
                    if choices.isEmpty {
                        Text("没有可见接口").foregroundStyle(.secondary)
                    } else {
                        Menu("选择接口") {
                            ForEach(choices) { item in
                                if choices.first?.id != item.id,
                                   choices.first(where: { $0.group == item.group })?.id == item.id {
                                    Divider()
                                }
                                Button(item.title, systemImage: item.symbol) { pending = item }
                                    .disabled(current == item.code)
                            }
                        }
                        .fixedSize()
                    }
                    Button("编辑列表…") { editing = true }
                }
                .sheet(isPresented: $editing, onDismiss: load) {
                    InputPresetEditor(settings: settings, reported: reported) { next in
                        try InputPresets.checkDisplay(display)
                        try InputPresetStore(uuid: display.uuid).save(next, replacing: settings)
                    }
                }
                .alert("切换显示器输入源？", isPresented: Binding(
                    get: { pending != nil }, set: { if !$0 { pending = nil } }
                ), presenting: pending) { item in
                    Button("切换") { select(settings, item) }
                    Button("取消", role: .cancel) {}
                } message: { item in
                    Text("将「\(display.name)」切换到「\(item.title)」后，这台 Mac 的画面会消失。请用显示器上的按键切回。")
                }
            }
            if let warning {
                LabeledContent(warning) { Button("重新读取列表", action: load) }
            }
        } header: {
            Text("输入源")
        } footer: {
            if settings?.enabled == true {
                Text("自定列表使用保存的编号。请按显示器标识核对接口。")
            } else if reported == nil {
                Text("手动列表使用标准编号。点按下方「读取能力」查看此屏报告的接口。")
            } else if !hasReport {
                Text("此屏未报告接口列表。请按显示器标识手动选择。")
            }
        }
        .task(id: display.uuid) { load() }
    }

    private var hasReport: Bool { reported?.isEmpty == false }

    private func load() {
        warning = nil
        do {
            try InputPresets.checkDisplay(display)
            settings = try InputPresetStore(uuid: display.uuid).read()
        } catch {
            settings = nil
            warning = error.localizedDescription
        }
    }
}

// MARK: - 以接口编号作稳定标识。名称留空时按编号生成，改动范围仅限本屏。
struct InputPresetEditor: View {
    let settings: InputPresets
    let reported: [UInt16]?
    let save: (InputPresets) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft: InputPresets
    @State private var number = ""
    @State private var resetting = false
    @State private var warning: String?

    init(settings: InputPresets, reported: [UInt16]?, save: @escaping (InputPresets) throws -> Void) {
        self.settings = settings
        self.reported = reported
        self.save = save
        _draft = State(initialValue: settings)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle("自定此显示器的输入源", isOn: Binding(
                get: { draft.enabled }, set: { draft.setEnabled($0, reported: reported) }
            ))
            .toggleStyle(.switch).font(.headline)
            Text(instructions).foregroundStyle(.secondary)
            if draft.enabled {
                HStack {
                    TextField("17 或 0x11", text: $number)
                        .frame(width: 112).textFieldStyle(.roundedBorder)
                        .accessibilityLabel("新接口编号").onSubmit(add)
                    Button("添加编号", systemImage: "plus", action: add).disabled(newCode == nil)
                    if !number.isEmpty && newCode == nil {
                        Text("编号重复或超出 1 至 255。").font(.caption).foregroundStyle(.orange)
                    }
                    Spacer()
                    Button("全部隐藏") {
                        for index in draft.entries.indices { draft.entries[index].group = 0 }
                    }
                    .disabled(draft.visible.isEmpty)
                }
                List {
                    ForEach($draft.entries) { $entry in
                        row($entry)
                    }
                }
                .listStyle(.bordered)
                Text("按第 1 至 4 组显示。同组按列表顺序排列。保存时不切换输入源。")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                Spacer()
            }
            if let warning { Text(warning).foregroundStyle(.orange) }
            HStack {
                Button("恢复默认列表…") { resetting = true }.disabled(draft.entries.isEmpty && !draft.enabled)
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存", action: commit).keyboardShortcut(.defaultAction)
                    .disabled(draft == settings || (draft.enabled && !number.isEmpty))
            }
        }
        .padding(22)
        .frame(width: 642, height: draft.enabled ? 482 : 210)
        .confirmationDialog("清除本屏自定列表并停用？", isPresented: $resetting) {
            Button("恢复默认列表", role: .destructive) {
                draft = InputPresets(uuid: settings.uuid)
                warning = nil
                number = ""
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("点按「保存」后生效。取消编辑可保留原列表。")
        }
    }

    private var instructions: String {
        if !draft.enabled { return "关闭后保留自定列表。优先使用显示器声明的接口，未读到声明时提供手动编号。" }
        if reported?.isEmpty != false {
            return "未读到接口声明。标准编号仅供手动选择。名称留空时使用标准名称。"
        }
        return "带勾的编号来自本次显示器声明，其余为手动编号。名称留空时使用标准名称。"
    }

    private func row(_ binding: Binding<InputPreset>) -> some View {
        let entry = binding.wrappedValue
        let index = draft.entries.firstIndex { $0.id == entry.id }
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.hex).monospaced()
                Text("十进制 \(entry.code)").font(.caption).foregroundStyle(.secondary)
            }
            .frame(width: 70, alignment: .leading)
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green).opacity(reported?.contains(entry.code) == true ? 1 : 0)
                .accessibilityHidden(true)
            Menu {
                ForEach(InputPreset.Icon.allCases, id: \.self) { icon in
                    Button(icon.title, systemImage: icon.rawValue) { binding.icon.wrappedValue = icon }
                }
            } label: {
                Image(systemName: entry.symbol)
            }
            .frame(width: 48).accessibilityLabel("更改图标")
            TextField(DDCInput.name(entry.code), text: binding.name)
                .textFieldStyle(.roundedBorder).accessibilityLabel("输入源名称")
            Picker("显示位置", selection: binding.group) {
                Text("隐藏").tag(0)
                ForEach(1...4, id: \.self) { group in Text("第 \(group) 组").tag(group) }
            }
            .labelsHidden().frame(width: 96)
            Button("上移", systemImage: "chevron.up") { move(entry, by: -1) }.disabled(index == 0)
            Button("下移", systemImage: "chevron.down") { move(entry, by: 1) }
                .disabled(index == draft.entries.count - 1)
            Button("删除", systemImage: "trash") { draft.entries.removeAll { $0.id == entry.id } }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .padding(.vertical, 4)
    }

    private var newCode: UInt16? {
        guard let value = InputPreset.parse(number), !draft.entries.contains(where: { $0.code == value }) else {
            return nil
        }
        return value
    }

    private func add() {
        guard let code = newCode else { return }
        draft.entries.append(InputPreset(code: code))
        number = ""
    }

    private func move(_ item: InputPreset, by offset: Int) {
        guard let index = draft.entries.firstIndex(where: { $0.id == item.id }),
              draft.entries.indices.contains(index + offset) else { return }
        draft.entries.swapAt(index, index + offset)
    }

    private func commit() {
        do {
            var value = draft
            for index in value.entries.indices {
                value.entries[index].name = value.entries[index].name.trimmingCharacters(in: .whitespaces)
            }
            try value.validate()
            try save(value)
            dismiss()
        } catch {
            warning = error.localizedDescription
        }
    }
}
