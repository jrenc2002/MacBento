/**
 * [INPUT]: 读取 VirtualStore 的配置、连接和创建失败原因。
 * [OUTPUT]: VirtualPanel 提供添加、编辑、连接、断开和启动恢复。
 * [POS]: 详情面板用本地草稿预览渲染尺寸，保存后才请求系统创建屏幕。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
struct VirtualPanel: View {
    @ObservedObject private var store = VirtualStore.shared
    @State private var editor: VirtualProfile?
    @State private var deleting: VirtualProfile?

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Image(systemName: "display.2")
                        .font(.largeTitle)
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("虚拟显示器").font(.headline)
                        Text("为远程访问或画中画添加独立桌面。")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("添加…", systemImage: "plus") { editor = store.draft() }
                        .disabled(!store.supported)
                }
                if !store.supported {
                    Label("此版 macOS 的虚拟显示器接口不兼容。", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
            } footer: {
                Text("退出应用会断开所有虚拟显示器。重新打开应用时，只连接已开启启动恢复的屏幕。")
            }

            ForEach(store.profiles) { profile in
                screenSection(profile)
            }
        }
        .formStyle(.grouped)
        .sheet(item: $editor) { profile in
            VirtualEditor(profile: profile, creating: !store.profiles.contains { $0.id == profile.id }) {
                profile, connect in
                store.save(profile)
                if connect { store.connect(profile) }
            }
        }
        .confirmationDialog("删除虚拟显示器？", isPresented: Binding(
            get: { deleting != nil },
            set: { if !$0 { deleting = nil } }
        ), titleVisibility: .visible, presenting: deleting) { profile in
            Button("删除“\(profile.name)”", role: .destructive) { store.remove(profile.id) }
        } message: { _ in
            Text("此操作将断开屏幕，并移除保存的配置。")
        }
    }

    private func screenSection(_ profile: VirtualProfile) -> some View {
        let connection = store.connections[profile.id]
        return Section {
            HStack(spacing: 12) {
                Image(systemName: "display")
                    .font(.title2)
                    .foregroundStyle(connection == nil ? Color.secondary : .accentColor)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(profile.name).font(.headline)
                    Text(description(profile)).foregroundStyle(.secondary).monospacedDigit()
                    if let connection {
                        Text("已连接 · ID \(String(connection.displayID))").font(.caption)
                    }
                }
                Spacer()
                if connection == nil {
                    Button("连接") { store.connect(profile) }.disabled(!store.supported)
                } else {
                    Button("断开") { store.disconnect(profile.id) }
                }
                Menu {
                    Button("编辑…", systemImage: "pencil") { editor = profile }
                        .disabled(connection != nil)
                    Button("删除…", systemImage: "trash", role: .destructive) { deleting = profile }
                } label: {
                    Label("更多操作", systemImage: "ellipsis.circle")
                        .labelStyle(.iconOnly)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help(connection == nil ? "更多操作" : "断开后可编辑")
            }
            Toggle("启动时连接", isOn: Binding(
                get: { profile.restoreOnLaunch },
                set: { store.setRestore($0, for: profile.id) }
            ))
            if let message = store.failures[profile.id] {
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
            }
        }
    }

    private func description(_ profile: VirtualProfile) -> String {
        let size = "\(profile.width) × \(profile.height)"
        let rate = profile.refreshRate.formatted(.number.precision(.fractionLength(0...3)))
        return "\(size) · \(rate) Hz" + (profile.hiDPI ? " · HiDPI" : "")
    }
}

// MARK: - 输入保留原文，避免无效数字被系统替换为上一次输入。

private struct VirtualEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var profile: VirtualProfile
    @State private var width: String
    @State private var height: String
    @State private var rate: String
    private let creating: Bool
    private let save: (VirtualProfile, Bool) -> Void
    private let presets = [(1280, 720), (1920, 1080), (1920, 1200), (2048, 1536),
                           (2560, 1440), (2560, 1600), (3440, 1440), (3840, 2160)]

    init(profile: VirtualProfile, creating: Bool, save: @escaping (VirtualProfile, Bool) -> Void) {
        _profile = State(initialValue: profile)
        _width = State(initialValue: String(profile.width))
        _height = State(initialValue: String(profile.height))
        _rate = State(initialValue: String(profile.refreshRate))
        self.creating = creating
        self.save = save
    }

    private var draft: VirtualProfile {
        var result = profile
        result.name = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
        result.width = UInt32(width) ?? 0
        result.height = UInt32(height) ?? 0
        result.refreshRate = Double(rate.replacingOccurrences(of: ",", with: ".")) ?? 0
        return result
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("名称", text: $profile.name)
                    LabeledContent("桌面尺寸") {
                        TextField("宽度", text: $width).labelsHidden().frame(width: 65)
                        Text("×").foregroundStyle(.secondary)
                        TextField("高度", text: $height).labelsHidden().frame(width: 65)
                        Button {
                            (width, height) = (height, width)
                        } label: {
                            Label("交换宽高", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .labelStyle(.iconOnly)
                        .help("交换宽高")
                        Menu("常用尺寸") {
                            ForEach(presets.indices, id: \.self) { index in
                                let size = presets[index]
                                Button("\(String(size.0)) × \(String(size.1))") {
                                    width = String(size.0)
                                    height = String(size.1)
                                }
                            }
                        }
                        .fixedSize()
                    }
                    LabeledContent("刷新率") {
                        TextField("刷新率", text: $rate).labelsHidden().frame(width: 65)
                        Text("Hz")
                    }
                    Toggle("高分辨率缩放（HiDPI）", isOn: $profile.hiDPI)
                    Toggle("启动时连接", isOn: $profile.restoreOnLaunch)
                } header: {
                    Text(creating ? "添加虚拟显示器" : "编辑虚拟显示器")
                } footer: {
                    if let problem = draft.problem {
                        Text(problem).foregroundStyle(.red)
                    } else {
                        Text("渲染尺寸为 \(draft.pixels) 像素。系统决定可用的分辨率和刷新率。")
                    }
                }
            }
            .formStyle(.grouped)
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            Divider()
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("仅保存") { submit(false) }.disabled(draft.problem != nil)
                Button("保存并连接") { submit(true) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(draft.problem != nil)
            }
            .padding()
        }
        .frame(width: 500, height: 400)
    }

    private func submit(_ connect: Bool) {
        save(draft, connect)
        dismiss()
    }
}
