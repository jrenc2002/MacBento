/**
 * [INPUT]: 观察 StreamSession 会话和各路暂停状态。与 StreamSetup 共用帧率和像素上限。
 * [OUTPUT]: StreamingPanel 选择窗口组、手动重开整屏方案。StreamOutputRow 展示播放命令和原屏定位提示。
 * [POS]: 详情页只持有本次来源读取和裁剪预览，离页时取消读取，播放由会话独立维持
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct StreamingPanel: View {
    @ObservedObject private var session = StreamSession.shared
    @State private var importing = false
    @State private var loading = false
    @State private var cropSheet: CropSheet?
    @State private var sourceRead: Task<Void, Never>?

    private struct CropSheet: Identifiable {
        let id = UUID()
        let output: UUID?
        let selection: StreamCrop
        let preview: CGImage?
    }

    var body: some View {
        Form {
            if !session.routes.entries.isEmpty { outputSection }
            StreamSetupControls(session: session) { setup in
                sourceRead?.cancel()
                sourceRead = Task { [session] in await session.reopen(setup) }
            }
            sourceSection
            Section("采集") {
                Picker("最高帧率", selection: $session.fps) {
                    ForEach(StreamSetup.rates, id: \.self) { rate in
                        Text("\(rate) 帧/秒").tag(rate)
                    }
                }
                Picker("长边上限", selection: $session.maxSide) {
                    Text("原始像素").tag(0)
                    ForEach(StreamSetup.lengths, id: \.self) { length in
                        Text("\(length, format: .number.grouping(.never)) 像素").tag(length)
                    }
                }
                Toggle("显示鼠标指针", isOn: $session.cursor)
            }
            .disabled(session.busy)
            styleSection
            StreamFilterControls(filters: $session.style.filters)
            if let route = session.routes.entries.first(where: { $0.id == session.editing }) {
                windowControls(route)
            }
        }
        .formStyle(.grouped)
        .onDisappear {
            sourceRead?.cancel()
            sourceRead = nil
            cropSheet = nil
            session.leaveSourcePanel()
        }
        .sheet(item: $cropSheet) { sheet in
            StreamCropEditor(selection: sheet.selection, preview: sheet.preview) { crop in
                if session.editing == sheet.output { session.style.crop = crop }
            }
        }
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
                    sourceRead?.cancel()
                    sourceRead = Task { [session] in await session.refresh() }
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
                StreamOutputRow(session: session, route: route)
            }
            if session.routes.entries.count > 1 {
                Button("全部停止", role: .destructive) { session.stopAll() }
            }
        } header: {
            Text("本地输出 · \(session.routes.entries.count) 路")
        } footer: {
            Text("右键画面可暂停或继续，按 Esc 停止。相同来源和采集设置共用一次采集。全部暂停时保留各自画面并停止采集。")
        }
    }

    private func windowControls(_ route: StreamRoute) -> some View {
        Section {
            LabeledContent("不透明度") {
                Slider(value: $session.options.opacity, in: 0...1, step: 0.01)
                    .accessibilityLabel("窗口不透明度")
                Text(Double(session.options.opacity), format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit().frame(width: 48)
            }
            Toggle("鼠标穿透", isOn: $session.options.clickThrough)
            if route.target == nil {
                LabeledContent("浮窗位置") {
                    Menu("移到屏幕…") {
                        ForEach(session.targets, id: \.streamID) { screen in
                            Button(screen.localizedName) { session.place(.center, on: screen) }
                        }
                    }
                    Menu("对齐到…") {
                        ForEach(StreamAnchor.allCases, id: \.self) { anchor in
                            Button(anchor.title) { session.place(anchor) }
                        }
                    }
                }
                Toggle("始终置顶", isOn: $session.options.floating)
                Toggle("锁定位置", isOn: $session.options.locked)
                Toggle("显示标题栏", isOn: $session.options.titleBar)
                Toggle("显示阴影", isOn: $session.options.shadow)
            }
            Button("恢复窗口") { session.restoreWindow(route.id) }
                .disabled(!session.needsRestore(route.id))
        } header: {
            Text("窗口 · \(route.title)").lineLimit(1)
        } footer: {
            Text("完全透明时自动穿透。切回本应用后按 ⌥⌘R 恢复所有串流窗口，也可在本地输出列表逐个恢复。")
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
            if let output = session.editing, session.isEditing(output) {
                StreamPresetControls(session: session, output: output).id(output)
            }
            LabeledContent("来源选区") {
                if session.style.crop != nil {
                    Button("取消裁剪") { session.style.crop = nil }
                }
                Button("裁剪…") {
                    cropSheet = CropSheet(output: session.editing, selection: session.style.crop ?? StreamCrop(),
                                          preview: session.cropPreview())
                }
            }
            Picker("缩放", selection: $session.style.scale) {
                ForEach(StreamImage.Scale.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            if session.style.scale.pixelAligned {
                Text("以采集帧为准，最小为原始大小。需要源像素时，请在开始前选择“原始像素”。")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                LabeledContent("缩放比例") {
                    Slider(value: $session.style.zoom, in: StreamImage.zoomRange, step: 0.05)
                        .accessibilityLabel("缩放比例")
                    Text(Double(session.style.zoom), format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit().frame(width: 48)
                }
            }
            Picker("画面对齐", selection: $session.style.anchor) {
                ForEach(StreamAnchor.allCases, id: \.self) { anchor in
                    Text(anchor.title).tag(anchor)
                }
            }
            Picker("顺时针旋转", selection: $session.style.rotation) {
                ForEach(StreamImage.rotations, id: \.self) { angle in
                    Text("\(angle)°").tag(angle)
                }
            }
            Toggle("水平镜像", isOn: $session.style.flipX)
            Toggle("垂直翻转", isOn: $session.style.flipY)
            Picker("基础色彩", selection: $session.style.color) {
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

@MainActor
struct StreamOutputRow: View {
    @ObservedObject var session: StreamSession
    let route: StreamRoute

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: route.title).lineLimit(1).help(route.title)
                let destination = route.target.flatMap { id in
                    session.targets.first { $0.streamID == id }?.localizedName
                } ?? "画中画"
                Text(route.paused ? "\(destination) · 已暂停" : "\(destination) · \(route.request.fps) 帧/秒")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if session.showsPointerHint(route) {
                    Label(StreamPointer.hint, systemImage: "cursorarrow")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
            if session.needsRestore(route.id) {
                Button("恢复窗口") { session.restoreWindow(route.id) }
            }
            Button(route.playbackAction, systemImage: route.playbackSymbol) { session.togglePlayback(route.id) }
                .disabled(session.busy)
            Button("显示") { session.show(route.id) }
            Button("停止", role: .destructive) { session.stop(route.id) }
        }
    }
}
