/**
 * [INPUT]: 观察 StreamSession 会话，用系统文件面板导入 .cube 色表
 * [OUTPUT]: StreamingPanel 选择窗口组，分配多路输出，独立调整每个窗口的画面
 * [POS]: 串流详情页不持有采集任务，切换侧栏后保留播放状态
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct StreamingPanel: View {
    @ObservedObject private var session = StreamSession.shared
    @State private var importing = false
    @State private var loading = false

    var body: some View {
        Form {
            if !session.routes.entries.isEmpty { outputSection }
            sourceSection
            Section("采集") {
                Picker("最高帧率", selection: $session.fps) {
                    ForEach([Int32(15), 24, 30, 60, 120], id: \.self) { rate in
                        Text("\(rate) 帧/秒").tag(rate)
                    }
                }
                Picker("长边上限", selection: $session.maxSide) {
                    ForEach([1280, 1920, 2560, 3840, 5120, 7680], id: \.self) { length in
                        Text("\(length, format: .number.grouping(.never)) 像素").tag(length)
                    }
                }
                Toggle("显示鼠标指针", isOn: $session.cursor)
            }
            .disabled(session.busy)
            styleSection
        }
        .formStyle(.grouped)
        .fileImporter(isPresented: $importing,
                      allowedContentTypes: [UTType(filenameExtension: "cube") ?? .plainText]) { selection in
            switch selection {
            case let .success(url): Task { await importCube(url) }
            case let .failure(error): session.message = error.localizedDescription
            }
        }
    }

    private var sourceSection: some View {
        Section {
            if !session.items.isEmpty {
                Picker("来源", selection: $session.source) {
                    if session.source == nil {
                        Text("选择屏幕或窗口").tag(StreamSource?.none)
                    }
                    ForEach(session.items) { item in
                        Text(verbatim: item.title).lineLimit(1).tag(Optional(item.id))
                    }
                }
                .disabled(session.busy)
            }
            if case .group = session.source { windowGroup }
            Picker("输出", selection: $session.target) {
                Text("画中画浮窗").tag(CGDirectDisplayID?.none)
                ForEach(session.targets, id: \.streamID) { screen in
                    if let id = screen.streamID, session.source?.display != id {
                        Text("全屏 · \(screen.localizedName)").tag(Optional(id))
                    }
                }
            }
            .disabled(session.busy)

            HStack {
                Button(session.items.isEmpty ? "读取屏幕与窗口" : "刷新来源") {
                    Task { await session.refresh() }
                }
                if session.busy { ProgressView().controlSize(.small) }
                Spacer()
                Button(session.target == nil ? "开始画中画" : "开始全屏串流") {
                    Task { await session.start() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(session.request == nil)
            }
            .disabled(session.busy)
            if let message = session.message {
                Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
                if session.needsPermission {
                    Button("打开屏幕录制设置") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            }
        } header: {
            Text("画中画与本地串流")
        } footer: {
            Text("读取来源需要屏幕录制权限。画面仅在本机播放，不保存录像或采集声音。")
        }
    }

    private var windowGroup: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("选择窗口 · 已选 \(session.selectedWindows.count) 个")
            let items = session.groupItems
            if items.isEmpty {
                Text("该屏幕上没有可用的窗口。").foregroundStyle(.secondary)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(items) { item in
                            if case let .window(id) = item.id {
                                Toggle(item.title, isOn: Binding(
                                    get: { session.selectedWindows.contains(id) },
                                    set: { include in
                                        if include { session.selectedWindows.insert(id) }
                                        else { session.selectedWindows.remove(id) }
                                    }
                                ))
                                .toggleStyle(.checkbox)
                                .lineLimit(1)
                                .help(item.title)
                            }
                        }
                    }
                    .padding(2)
                }
                .frame(height: CGFloat(min(items.count, 6)) * 25)
                Text("只显示所选窗口在该屏幕上的部分，保留窗口的相对位置。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .disabled(session.busy)
    }

    private var outputSection: some View {
        Section {
            ForEach(session.routes.entries) { route in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: route.title).lineLimit(1).help(route.title)
                        let destination = route.target.flatMap { id in
                            session.targets.first { $0.streamID == id }?.localizedName
                        } ?? "画中画"
                        Text("\(destination) · \(route.request.fps) 帧/秒")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("显示") { session.show(route.id) }
                    Button("停止", role: .destructive) { session.stop(route.id) }
                }
            }
            if session.routes.entries.count > 1 {
                Button("全部停止", role: .destructive) { session.stopAll() }
            }
        } header: {
            Text("本地输出 · \(session.routes.entries.count) 路")
        } footer: {
            Text("按 Esc 停止当前播放窗口。相同来源和采集设置的多个输出共享一次采集。")
        }
    }

    private var styleSection: some View {
        Section("播放画面") {
            if !session.routes.entries.isEmpty {
                Picker("调整对象", selection: $session.editing) {
                    Text("新建输出的默认设置").tag(UUID?.none)
                    ForEach(session.routes.entries) { route in
                        Text(verbatim: route.title).lineLimit(1).tag(Optional(route.id))
                    }
                }
            }
            Picker("缩放", selection: $session.style.fill) {
                Text("完整显示").tag(false)
                Text("裁切填充").tag(true)
            }
            Picker("顺时针旋转", selection: $session.style.rotation) {
                ForEach([0, 90, 180, 270], id: \.self) { angle in
                    Text("\(angle)°").tag(angle)
                }
            }
            Toggle("水平镜像", isOn: $session.style.flipX)
            Toggle("垂直翻转", isOn: $session.style.flipY)
            Picker("色彩滤镜", selection: $session.style.color) {
                ForEach(StreamImage.ColorMode.allCases, id: \.self) { mode in
                    if mode != .custom || session.style.cube != nil {
                        Text(mode.rawValue).tag(mode)
                    }
                }
            }
            LabeledContent("三维色表") {
                if let cube = session.style.cube {
                    Text(verbatim: cube.name).lineLimit(1).truncationMode(.middle)
                }
                if loading { ProgressView().controlSize(.small) }
                Button("导入 .cube…") { importing = true }.disabled(loading)
            }
            Button("还原画面") { session.style = StreamImage() }.disabled(loading)
        }
    }

    private func importCube(_ url: URL) async {
        let destination = session.editing
        loading = true
        let granted = url.startAccessingSecurityScopedResource()
        defer {
            if granted { url.stopAccessingSecurityScopedResource() }
            loading = false
        }
        do {
            let cube = try await StreamCube.load(url)
            guard session.editing == destination else { return }
            session.style.cube = cube
            session.style.color = .custom
            session.message = nil
        } catch {
            session.message = error.localizedDescription
        }
    }
}
