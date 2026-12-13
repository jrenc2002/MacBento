/**
 * [INPUT]: 接收 VirtualDraft 的编辑目的和显示参数，读取 VirtualStore 的配置与 Workspace 的原生比例。
 * [OUTPUT]: VirtualEditor 预览缩放档位，提交显示参数、关联条件和手动连接意图。副本默认仅保存。
 * [POS]: 新建、复制与编辑统一预览。提交前复核副本名称和序列号，取消时不写偏好。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct VirtualEditor: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var workspace: Workspace
    @ObservedObject private var store = VirtualStore.shared
    @State private var draft: VirtualDraft
    @State private var matching = false
    private let save: (VirtualProfile, Bool) -> Void

    private let presets: [(String, [(Int, Int)])] = [
        ("16∶9", [(1280, 720), (1920, 1080), (2560, 1440), (3840, 2160), (5120, 2880)]),
        ("16∶10", [(1440, 900), (1920, 1200), (2560, 1600), (3840, 2400)]),
        ("4∶3", [(1024, 768), (1600, 1200), (2048, 1536)]),
        ("3∶2", [(1440, 960), (2160, 1440), (3000, 2000)]),
        ("21∶9 与超宽屏", [(2520, 1080), (2560, 1080), (3360, 1440), (3440, 1440)]),
        ("32∶9", [(3840, 1080), (5120, 1440)]),
        ("9∶16", [(720, 1280), (1080, 1920), (1440, 2560)]),
        ("1∶1", [(1080, 1080), (1440, 1440), (2160, 2160)])
    ]

    init(draft: VirtualDraft, save: @escaping (VirtualProfile, Bool) -> Void) {
        _draft = State(initialValue: draft)
        self.save = save
    }

    var body: some View {
        let value = draft.preview
        let problem = value.problem ?? draft.copyProblem(among: store.profiles)
        VStack(spacing: 0) {
            Form {
                Section(draft.purpose.rawValue) {
                    TextField("名称", text: $draft.profile.name)
                    if draft.purpose == .copy {
                        Text("已复制显示参数。副本不继承关联屏幕和启动选项。")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    if draft.purpose != .edit {
                        DisclosureGroup("匹配实体屏或自定宽高比", isExpanded: $matching) {
                            if matching {
                                VirtualMatchControls(draft: $draft, choices: VirtualMatch.options(
                                    workspace.screens, physical: store.physicalScreens
                                ))
                            }
                        }
                    }
                    modeRow("首选模式", $draft.primary, primary: true)
                    Toggle("高分辨率缩放（HiDPI）", isOn: $draft.profile.hiDPI)
                    sizeControls(value)
                    if !value.link.configured {
                        Toggle("启动时连接", isOn: $draft.profile.restoreOnLaunch)
                    }
                }

                VirtualLinkSection(link: $draft.profile.link)

                Section("其他模式") {
                    Toggle("自动添加同宽高比的分辨率", isOn: $draft.profile.includeScaledModes)
                    if value.includeScaledModes {
                        scaleControls
                        if value.automaticModes.isEmpty {
                            Text("当前尺寸没有其他可用的同比例模式。").foregroundStyle(.secondary)
                        } else {
                            DisclosureGroup("自动生成 \(value.automaticModes.count) 个模式") {
                                ForEach(value.automaticModes, id: \.self) { mode in
                                    Text("\(String(mode.width)) × \(String(mode.height))")
                                        .monospacedDigit()
                                }
                            }
                        }
                    }
                    ForEach($draft.additions) { $row in
                        HStack {
                            modeRow("自定模式", $row)
                            Button("移除", systemImage: "minus.circle") { [id = row.id] in
                                draft.additions.removeAll { $0.id == id }
                            }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                        }
                    }
                    Button("添加自定模式", systemImage: "plus") {
                        draft.additions.append(VirtualModeDraft(draft.primary.mode))
                    }
                }
            }
            .formStyle(.grouped)
            .textFieldStyle(.roundedBorder)
            Divider()
            VStack(alignment: .leading, spacing: 12) {
                if let problem {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                } else {
                    Text("首选模式渲染为 \(value.pixels) 像素。共提交 \(value.modes.count) 个模式。")
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Spacer()
                    Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                    saveButton(connect: !draft.connectByDefault)
                        .disabled(problem != nil)
                    saveButton(connect: draft.connectByDefault)
                        .keyboardShortcut(.defaultAction)
                        .disabled(problem != nil)
                }
            }
            .padding()
        }
        .frame(width: 580, height: 620)
    }

    private func sizeControls(_ value: VirtualProfile) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Picker("物理尺寸", selection: Binding(get: { draft.unit }, set: { draft.setUnit($0) })) {
                    ForEach(VirtualDraft.Unit.allCases, id: \.self) { unit in
                        Text(unit.rawValue).tag(unit)
                    }
                }
                if draft.unit != .automatic {
                    TextField(draft.unit.rawValue, text: $draft.amount)
                        .labelsHidden().frame(width: 105).multilineTextAlignment(.trailing)
                }
            }
            if let size = value.physicalSize {
                Text("按首选模式计算 · " + size.summary)
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var scaleControls: some View {
        Picker("缩放档位", selection: $draft.spacing) {
            Text("常用").tag(nil as VirtualScaleRange.Unit?)
            Text("百分比").tag(VirtualScaleRange.Unit.percent as VirtualScaleRange.Unit?)
            Text("比例倍数").tag(VirtualScaleRange.Unit.multiple as VirtualScaleRange.Unit?)
        }
        .pickerStyle(.segmented)
        if let spacing = draft.spacing {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("起点")
                    percentInput("起点", $draft.start)
                    Spacer()
                    Text("终点")
                    percentInput("终点", $draft.end)
                    Spacer()
                    Text("步长")
                    if spacing == .multiple {
                        TextField("倍数", text: $draft.multiple).labelsHidden().frame(width: 64)
                        Text("倍").foregroundStyle(.secondary)
                    } else {
                        percentInput("步长", $draft.step)
                    }
                }
                let mode = draft.primary.mode
                if spacing == .multiple, mode.width > 0, mode.height > 0 {
                    let unit = mode.divisor
                    Text("每倍增加 \(mode.width / unit) × \(mode.height / unit) 像素。起点和终点按首选尺寸的百分比计算。")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Text("最多生成 \(VirtualScaleRange.limit) 档。略过重复和超出尺寸范围的模式。")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private func percentInput(_ title: String, _ value: Binding<String>) -> some View {
        HStack(spacing: 4) {
            TextField(title, text: value).labelsHidden().frame(width: 64).multilineTextAlignment(.trailing)
            Text("%").foregroundStyle(.secondary)
        }
    }

    private func modeRow(_ title: String, _ input: Binding<VirtualModeDraft>, primary: Bool = false) -> some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                TextField("宽度", text: input.width).frame(width: 62)
                Text("×").foregroundStyle(.secondary)
                TextField("高度", text: input.height).frame(width: 62)
                TextField("刷新率", text: input.rate).frame(width: 66)
                Text("Hz")
                Button {
                    if primary { draft.rotate() }
                    else { input.wrappedValue.rotate() }
                } label: {
                    Label(primary ? "旋转全部模式" : "交换宽高", systemImage: "arrow.triangle.2.circlepath")
                }
                .labelStyle(.iconOnly)
                .help(primary ? "旋转全部模式" : "仅交换此模式的宽高")
                Menu("比例预设") {
                    ForEach(presets.indices, id: \.self) { index in
                        let group = presets[index]
                        Menu(group.0) {
                            ForEach(group.1.indices, id: \.self) { offset in
                                let size = group.1[offset]
                                Button("\(String(size.0)) × \(String(size.1))") {
                                    if primary {
                                        draft.setPrimary(width: size.0, height: size.1)
                                    } else {
                                        input.width.wrappedValue = String(size.0)
                                        input.height.wrappedValue = String(size.1)
                                    }
                                }
                            }
                        }
                    }
                }
                .fixedSize()
            }
            .labelsHidden()
            .multilineTextAlignment(.trailing)
        }
    }

    private func saveButton(connect: Bool) -> some View {
        let linked = draft.profile.link.configured
        let title = connect ? (linked ? "保存并手动连接" : "保存并连接") : (linked ? "保存并应用规则" : "仅保存")
        return Button(title) {
            guard draft.copyProblem(among: store.profiles) == nil else { return }
            save(draft.preview, connect)
            dismiss()
        }
    }
}

// MARK: - 沿用显示器组的 UUID 选择方式，保留已离线的实体屏。

private struct VirtualLinkSection: View {
    @Binding var link: VirtualLink
    @ObservedObject private var store = VirtualStore.shared

    var body: some View {
        let online = store.physicalScreens
        let devices = link.members.merging(online) { _, current in current }
        Section {
            DisclosureGroup(link.configured ? "关联实体屏幕（\(link.members.count)）" : "关联实体屏幕") {
                if devices.isEmpty {
                    Text("没有检测到可关联的实体屏幕。").foregroundStyle(.secondary)
                }
                ForEach(devices.keys.sorted(), id: \.self) { id in
                    let name = devices[id] ?? id
                    let suffix = online[id] == nil ? "（离线）" : ""
                    Toggle(name + " · " + id.suffix(6) + suffix, isOn: Binding(
                        get: { link.members[id] != nil },
                        set: { included in link.members[id] = included ? name : nil }
                    ))
                }
                if link.members.count > 1 {
                    Picker("自动连接条件", selection: $link.requireAll) {
                        Text("任一关联屏在线").tag(false)
                        Text("全部关联屏在线").tag(true)
                    }
                }
            }
        } footer: {
            if link.configured {
                Text("关联条件优先于启动偏好。条件失效时只断开自动连接。手动断开后，条件下次满足时再连接。")
            }
        }
    }
}
