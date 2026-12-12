/**
 * [INPUT]: 按 VirtualProfile 生成本地草稿，合并 VirtualStore 的在线实体屏与已保存成员。
 * [OUTPUT]: VirtualEditor 提交显示模式、关联条件和手动连接意图。
 * [POS]: 表单支持移除离线成员。保存前不改变已有连接规则。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

// MARK: - 保存输入原文，避免无效数字被替换为上一次输入。

private struct ModeDraft: Identifiable {
    let id = UUID()
    var width: String
    var height: String
    var rate: String

    init(_ mode: VirtualMode) {
        width = String(mode.width)
        height = String(mode.height)
        rate = String(mode.refreshRate)
    }

    var mode: VirtualMode {
        VirtualMode(width: UInt32(width) ?? 0, height: UInt32(height) ?? 0,
                    refreshRate: Double(rate.replacingOccurrences(of: ",", with: ".")) ?? 0)
    }
}

struct VirtualEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var profile: VirtualProfile
    @State private var primary: ModeDraft
    @State private var additions: [ModeDraft]
    private let creating: Bool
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

    init(profile: VirtualProfile, creating: Bool, save: @escaping (VirtualProfile, Bool) -> Void) {
        _profile = State(initialValue: profile)
        _primary = State(initialValue: ModeDraft(profile.primary))
        _additions = State(initialValue: profile.customModes.map(ModeDraft.init))
        self.creating = creating
        self.save = save
    }

    private var draft: VirtualProfile {
        var result = profile
        result.name = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let mode = primary.mode
        result.width = mode.width
        result.height = mode.height
        result.refreshRate = mode.refreshRate
        result.customModes = additions.map(\.mode)
        return result
    }

    var body: some View {
        let value = draft
        VStack(spacing: 0) {
            Form {
                Section(creating ? "添加虚拟显示器" : "编辑虚拟显示器") {
                    TextField("名称", text: $profile.name)
                    modeRow("首选模式", $primary)
                    Toggle("高分辨率缩放（HiDPI）", isOn: $profile.hiDPI)
                    if !profile.link.configured {
                        Toggle("启动时连接", isOn: $profile.restoreOnLaunch)
                    }
                }

                VirtualLinkSection(link: $profile.link)

                Section("其他模式") {
                    Toggle("自动添加同宽高比的分辨率", isOn: $profile.includeScaledModes)
                    if value.includeScaledModes {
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
                    ForEach($additions) { $row in
                        HStack {
                            modeRow("自定模式", $row)
                            Button("移除", systemImage: "minus.circle") { [id = row.id] in
                                additions.removeAll { $0.id == id }
                            }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                        }
                    }
                    Button("添加自定模式", systemImage: "plus") {
                        additions.append(ModeDraft(primary.mode))
                    }
                }
            }
            .formStyle(.grouped)
            .textFieldStyle(.roundedBorder)
            Divider()
            VStack(alignment: .leading, spacing: 12) {
                if let problem = value.problem {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                } else {
                    Text("首选模式渲染为 \(value.pixels) 像素。共提交 \(value.modes.count) 个模式。")
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Spacer()
                    Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                    if value.link.configured {
                        Button("保存并手动连接") { submit(true) }.disabled(value.problem != nil)
                        Button("保存并应用规则") { submit(false) }
                            .keyboardShortcut(.defaultAction)
                            .disabled(value.problem != nil)
                    } else {
                        Button("仅保存") { submit(false) }.disabled(value.problem != nil)
                        Button("保存并连接") { submit(true) }
                            .keyboardShortcut(.defaultAction)
                            .disabled(value.problem != nil)
                    }
                }
            }
            .padding()
        }
        .frame(width: 575, height: 570)
    }

    private func modeRow(_ title: String, _ input: Binding<ModeDraft>) -> some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                TextField("宽度", text: input.width).frame(width: 62)
                Text("×").foregroundStyle(.secondary)
                TextField("高度", text: input.height).frame(width: 62)
                TextField("刷新率", text: input.rate).frame(width: 66)
                Text("Hz")
                Button {
                    let previous = input.wrappedValue
                    input.width.wrappedValue = previous.height
                    input.height.wrappedValue = previous.width
                } label: {
                    Label("交换宽高", systemImage: "arrow.triangle.2.circlepath")
                }
                .labelStyle(.iconOnly)
                .help("交换宽高")
                Menu("比例预设") {
                    ForEach(presets.indices, id: \.self) { index in
                        let group = presets[index]
                        Menu(group.0) {
                            ForEach(group.1.indices, id: \.self) { offset in
                                let size = group.1[offset]
                                Button("\(String(size.0)) × \(String(size.1))") {
                                    input.width.wrappedValue = String(size.0)
                                    input.height.wrappedValue = String(size.1)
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

    private func submit(_ connect: Bool) {
        save(draft, connect)
        dismiss()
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
