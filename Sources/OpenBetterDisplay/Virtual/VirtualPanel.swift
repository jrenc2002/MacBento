/**
 * [INPUT]: 读取 VirtualStore 的配置、连接和创建失败原因，调用 VirtualEditor 编辑多个模式。
 * [OUTPUT]: VirtualPanel 提供添加、编辑、连接、断开和启动恢复。
 * [POS]: 详情面板展示提交的模式数，保留离线配置与活动连接的边界。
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
        let count = profile.modes.count
        let summary = count > 1 ? " · \(count) 个模式" : ""
        return "\(size) · \(rate) Hz" + (profile.hiDPI ? " · HiDPI" : "") + summary
    }
}
