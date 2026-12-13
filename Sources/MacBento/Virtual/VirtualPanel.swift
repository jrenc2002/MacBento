/**
 * [INPUT]: 读取 VirtualStore 的配置、实体屏快照、连接来源和创建失败原因。
 * [OUTPUT]: VirtualPanel 显示首选模式和物理尺寸，提供启动恢复、关联状态、手动接管与复制入口。
 * [POS]: 原配置只允许离线编辑。在线也能复制，统一交给 VirtualEditor 确认。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
struct VirtualPanel: View {
    @ObservedObject private var store = VirtualStore.shared
    @State private var editor: VirtualDraft?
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
                    Button("添加…", systemImage: "plus") { editor = VirtualDraft(store.draft(), purpose: .create) }
                        .disabled(!store.supported)
                }
                if !store.supported {
                    Label("此版 macOS 的虚拟显示器接口不兼容。", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
            } footer: {
                Text("退出应用会断开所有虚拟显示器。重新打开时，已关联的屏幕按在线条件连接，其他屏幕按启动偏好连接。")
            }

            ForEach(store.profiles) { profile in
                screenSection(profile)
            }
        }
        .formStyle(.grouped)
        .sheet(item: $editor) { draft in
            VirtualEditor(draft: draft) { profile, connect in
                store.save(profile, connectManually: connect)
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
                    if profile.size != .automatic, let size = profile.physicalSize {
                        Text(size.summary).font(.caption).foregroundStyle(.secondary)
                    }
                    if let connection {
                        let kind = !profile.link.configured ? "已连接" :
                            (store.automaticConnections.contains(profile.id) ? "已自动连接" : "已手动连接")
                        Text("\(kind) · ID \(String(connection.displayID))").font(.caption)
                    }
                }
                Spacer()
                if connection == nil {
                    Button(profile.link.configured ? "手动连接" : "连接") { store.connect(profile) }
                        .disabled(!store.supported)
                } else {
                    Button("断开") { store.disconnect(profile.id) }
                }
                Menu {
                    if store.automaticConnections.contains(profile.id) {
                        Button("改为手动连接", systemImage: "hand.raised") { store.connect(profile) }
                    }
                    Button("编辑…", systemImage: "pencil") { editor = VirtualDraft(profile) }
                        .disabled(connection != nil)
                    Button("复制为新配置…", systemImage: "doc.on.doc") { editor = store.copyDraft(of: profile) }
                    Button("删除…", systemImage: "trash", role: .destructive) { deleting = profile }
                } label: {
                    Label("更多操作", systemImage: "ellipsis.circle")
                        .labelStyle(.iconOnly)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help(connection == nil ? "更多操作" : "可复制为新配置。断开后可编辑原配置。")
            }
            if profile.link.configured {
                linkSummary(profile)
            } else {
                Toggle("启动时连接", isOn: Binding(
                    get: { profile.restoreOnLaunch },
                    set: { store.setRestore($0, for: profile.id) }
                ))
            }
            if let message = store.failures[profile.id] {
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
            }
        }
    }

    private func linkSummary(_ profile: VirtualProfile) -> some View {
        let link = profile.link
        let online = store.physicalScreens
        let count = link.members.keys.filter { online[$0] != nil }.count
        let names = link.members.values.sorted().joined(separator: "、")
        return VStack(alignment: .leading, spacing: 4) {
            Text("关联屏幕 · \(count)/\(link.members.count) 在线")
            Text(names).foregroundStyle(.secondary)
            if store.connections[profile.id] != nil && !store.automaticConnections.contains(profile.id) {
                Text("手动连接会保留至主动断开或退出应用。")
            } else if link.matches(online) && store.connections[profile.id] == nil {
                Text("自动连接已暂停。条件下次满足时重试。")
            } else {
                Text(link.requireAll ? "全部关联屏在线时自动连接。" : "任一关联屏在线时自动连接。")
            }
        }
        .font(.callout)
    }

    private func description(_ profile: VirtualProfile) -> String {
        let size = "\(profile.width) × \(profile.height)"
        let rate = profile.refreshRate.formatted(.number.precision(.fractionLength(0...3)))
        let count = profile.modes.count
        let summary = count > 1 ? " · \(count) 个模式" : ""
        return "\(size) · \(rate) Hz" + (profile.hiDPI ? " · HiDPI" : "") + summary
    }
}
