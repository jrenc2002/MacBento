/**
 * [INPUT]: LauncherIndex 在后台读取应用名称。LauncherSearchField 提交搜索词，QuickCalculation 识别算式、单位和时间。
 * [OUTPUT]: LauncherPanel 以回车复制默认结果，其他输入打开选中应用。收藏与搜索结果共用选择。
 * [POS]: 快速启动详情页。仅可见行加载图标，离开页面时取消扫描，没有常驻监听器。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct LauncherPanel: View {
    @State private var index = LauncherIndex()
    @State private var refresh = UUID()
    @State private var loading = true
    @State private var failure: String?
    @State private var copied = false

    var body: some View {
        let calculation = QuickCalculation.result(for: index.query)
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                LauncherSearchField(query: $index.query, move: { index.move(by: $0) }) {
                    if let calculation { copied = CalculationCard.copy(calculation) }
                    else if let item = index.selected { open(item) }
                }
                Picker("显示应用", selection: $index.favoritesOnly) {
                    Text("全部").tag(false)
                    Text("收藏").tag(true)
                }
                .labelsHidden().pickerStyle(.segmented).frame(width: 132)
                Button("刷新应用", systemImage: "arrow.clockwise") { refresh = UUID() }
                    .labelStyle(.iconOnly).help("重新读取应用目录").disabled(loading)
            }
            .padding(.horizontal, 22).padding(.vertical, 16)
            Divider()
            if let calculation {
                CalculationCard(result: calculation, copied: $copied).padding(20)
                Spacer()
            } else {
                results
            }
            Divider()
            HStack(spacing: 9) {
                if loading {
                    ProgressView().controlSize(.small)
                    Text("正在读取应用…")
                } else {
                    Text("\(index.results.count) 个应用").monospacedDigit()
                }
                Spacer()
                if calculation != nil {
                    Text("↩ 复制结果")
                } else {
                    Text("↑ ↓ 选择")
                    Text("↩ 打开")
                }
            }
            .font(.callout).foregroundStyle(.secondary)
            .padding(.horizontal, 22).padding(.vertical, 12)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onChange(of: index.query) { copied = false }
        .task(id: refresh) {
            loading = true
            let apps = await LauncherIndex.scan()
            guard !Task.isCancelled else { return }
            index.replace(with: apps)
            loading = false
        }
        .alert("无法打开应用", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("好") { failure = nil }
        } message: { Text(failure ?? "") }
    }

    @ViewBuilder private var results: some View {
        if index.results.isEmpty {
            Group {
                if loading {
                    Color.clear
                } else if !index.query.isEmpty {
                    ContentUnavailableView {
                        Label("没有匹配的应用", systemImage: "magnifyingglass")
                    } description: {
                        Text(index.favoritesOnly ? "试试搜索全部应用。" : "试试拼音、首字母、“27 英寸转厘米”或“时间 1704067200”。")
                    } actions: {
                        if index.favoritesOnly { Button("搜索全部") { index.favoritesOnly = false } }
                        Button("清除搜索") { index.query = "" }
                    }
                } else if index.favoritesOnly {
                    ContentUnavailableView("还没有收藏", systemImage: "star",
                                           description: Text("在“全部”中点击应用旁的星标。"))
                } else {
                    ContentUnavailableView("没有发现应用", systemImage: "square.grid.2x2",
                                           description: Text("检查应用目录后刷新。"))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(index.results) { item in
                            LauncherRow(item: item, selected: index.selection == item.id,
                                        favorite: index.favorites.contains(item.id),
                                        open: { open(item) }, toggle: { index.toggleFavorite(item.id) })
                        }
                    }
                    .padding(12)
                }
                .onChange(of: index.selection) { _, selected in
                    if let selected { reader.scrollTo(selected) }
                }
            }
        }
    }

    private func open(_ item: LauncherItem) {
        Task { @MainActor in
            do {
                _ = try await NSWorkspace.shared.openApplication(at: item.url, configuration: .init())
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}

private struct LauncherRow: View {
    let item: LauncherItem
    let selected: Bool
    let favorite: Bool
    let open: () -> Void
    let toggle: () -> Void
    @State private var icon: NSImage?
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 12) {
            Button(action: open) {
                HStack(spacing: 12) {
                    Group {
                        if let icon { Image(nsImage: icon).resizable() }
                        else { Image(systemName: "app.dashed").foregroundStyle(.secondary) }
                    }
                    .frame(width: 38, height: 38)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.name).font(.body.weight(.medium))
                        Text(verbatim: item.url.abbreviatedPath).font(.caption).foregroundStyle(.secondary)
                            .truncationMode(.middle)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                    if selected { Image(systemName: "return").foregroundStyle(.secondary) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button(favorite ? "取消收藏" : "收藏", systemImage: favorite ? "star.fill" : "star", action: toggle)
                .foregroundStyle(favorite ? Color.orange : .secondary)
                .help(favorite ? "取消收藏" : "收藏应用")
            Button("在访达中显示", systemImage: "folder") {
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            }
            .help("在访达中显示")
        }
        .buttonStyle(.borderless).labelStyle(.iconOnly)
        .padding(.vertical, 8).padding(.horizontal, 12)
        .background(selected ? Color.accentColor.opacity(0.13) : Color.primary.opacity(hovered ? 0.045 : 0),
                    in: RoundedRectangle(cornerRadius: 9))
        .onHover { hovered = $0 }
        .onAppear { icon = NSWorkspace.shared.icon(forFile: item.url.path) }
        .onDisappear { icon = nil }
    }
}

private extension URL {
    var abbreviatedPath: String { (path as NSString).abbreviatingWithTildeInPath }
}
