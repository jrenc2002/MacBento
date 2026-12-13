/**
 * [INPUT]: WindowTiler 给出最近两款应用。WindowSnapSession 提供可选拖动分屏。WindowPresetStore 供网格和八个拖动区域共用。
 * [OUTPUT]: TilingPanel 提供预设、边角绑定和双窗排列。WindowStepPicker 只在页面内记住步长。WindowSnapAreaGrid 预览各区域的放置位置。
 * [POS]: 分屏的原生工具页。配置区域不读取目标窗口或开启监听。替换和删除预设后重新载入绑定。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
struct TilingPanel: View {
    @ObservedObject private var tiler = WindowTiler.shared
    @EnvironmentObject private var workspace: Workspace
    @AppStorage(WindowTiler.gapKey) private var gap = 0
    @State private var trusted = WindowAccess.trusted
    @State private var multiple = NSScreen.screens.count > 1
    @State private var presets: [WindowPreset] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    if let icon = tiler.target?.icon {
                        Image(nsImage: icon).resizable().frame(width: 40, height: 40)
                    } else {
                        Image(systemName: "macwindow").font(.title).foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tiler.target?.localizedName ?? "先切换到要分屏的应用")
                            .font(.headline).lineLimit(1)
                        Text("操作最近使用的应用窗口。可从菜单栏直接分屏。")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button("快捷键", systemImage: "command") { workspace.page = .shortcuts }
                        .buttonStyle(.plain).padding(.horizontal, 12).padding(.vertical, 7).toolSurface(radius: 17)
                }
                if !trusted {
                    HStack(spacing: 12) {
                        Image(systemName: "accessibility").foregroundStyle(.blue).font(.title2)
                        Text("移动其他应用的窗口需要辅助功能权限。").frame(maxWidth: .infinity, alignment: .leading)
                        Button("请求授权…") { WindowAccess.requestAccess() }.buttonStyle(.borderedProminent)
                    }
                    .padding(13).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 13))
                } else if let message = tiler.message {
                    Label(message, systemImage: tiler.failed ? "exclamationmark.triangle" : "checkmark.circle")
                        .foregroundStyle(tiler.failed ? Color.orange : Color.secondary)
                }
                WindowSnapControl(session: .shared, trusted: trusted, presets: presets)
                let pair = tiler.appPair
                WindowPairPicker(names: pair?.names, ready: trusted) { action in
                    tiler.applyPair(action, expected: pair)
                }
                let ready = trusted && tiler.target?.isTerminated == false
                WindowStepPicker(ready: ready, apply: tiler.apply(_:distance:)) { tiler.apply(.tileRestore) }
                WindowGridPicker(ready: ready,
                                 apply: { tiler.apply($0) }, applyPreset: { tiler.apply($0) }, presets: $presets)
                ForEach(WindowTile.groups, id: \.title) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(group.title).font(.headline)
                        HStack(spacing: 10) {
                            ForEach(group.tiles, id: \.self) { tile in
                                Button { tiler.apply(tile) } label: { TilePreview(tile: tile) }
                                    .buttonStyle(.plain)
                                    .disabled(!trusted || (tile.crossesScreens && !multiple))
                                    .help(tile.crossesScreens && !multiple ? "需要第二块屏幕" : tile.title)
                            }
                        }
                    }
                }
                HStack {
                    Label("窗口间距", systemImage: "arrow.left.and.right")
                    Spacer()
                    Slider(value: Binding(get: { Double(gap) }, set: { gap = Int($0) }), in: 0...32, step: 1)
                        .accessibilityLabel("窗口间距").frame(maxWidth: 180)
                    Text("\(gap) 点").monospacedDigit().frame(minWidth: 44, alignment: .trailing)
                }
                Text("分屏避开菜单栏和程序坞。还原会回到连续分屏前的位置。全屏窗口需先退出全屏。")
                    .font(.callout).foregroundStyle(.secondary)
            }
            .padding(24)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            trusted = WindowAccess.trusted
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            multiple = NSScreen.screens.count > 1
        }
    }
}

// MARK: - 步长只在页面内保留。点击时才查询目标窗口，贴边和移动共用间距。
struct WindowStepPicker: View {
    let ready: Bool
    let apply: (WindowStep, WindowStep.Distance) -> Void
    let restore: () -> Void
    @State private var distance: WindowStep.Distance = .normal

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("窗口微调", systemImage: "arrow.up.and.down.and.arrow.left.and.right").font(.headline)
                Spacer()
                Picker("每次调整", selection: $distance) {
                    ForEach(WindowStep.Distance.allCases, id: \.self) { value in
                        Text("\(value.rawValue) 点").tag(value)
                    }
                }
                .labelsHidden().pickerStyle(.segmented).fixedSize()
            }
            VStack(spacing: 8) {
                HStack {
                    action(.left, "arrow.left")
                    action(.right, "arrow.right")
                    action(.up, "arrow.up")
                    action(.down, "arrow.down")
                }
                HStack {
                    action(.alignLeft, "arrow.left.to.line")
                    action(.alignRight, "arrow.right.to.line")
                    action(.alignTop, "arrow.up.to.line")
                    action(.alignBottom, "arrow.down.to.line")
                }
                HStack {
                    action(.shrink, "arrow.down.right.and.arrow.up.left")
                    action(.grow, "arrow.up.left.and.arrow.down.right")
                    Button(action: restore) {
                        Label("还原窗口", systemImage: "arrow.uturn.backward").frame(maxWidth: .infinity)
                    }
                }
            }
            .disabled(!ready)
            Text("移动和贴边保持窗口大小。放大和缩小同时改变宽高。还原会回到连续分屏前的位置。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(14).toolSurface(radius: 16)
    }

    private func action(_ step: WindowStep, _ symbol: String) -> some View {
        Button { apply(step, distance) } label: {
            Label(step.title, systemImage: symbol).frame(maxWidth: .infinity)
        }
    }
}

// MARK: - 授权只由页面上方的请求按钮触发。已有偏好遇到权限缺失时仍可关闭。
struct WindowSnapControl: View {
    @ObservedObject var session: WindowSnapSession
    let trusted: Bool
    var presets: [WindowPreset] = []
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(get: { session.enabled }, set: session.setEnabled)) {
                Label("拖动分屏", systemImage: "rectangle.split.2x2").font(.headline)
            }
            .toggleStyle(.switch)
            .disabled(!trusted && !session.enabled)
            Text("按住 ⇧ 再拖动前台窗口。默认四边对半分，四角分四格。出现预览后先松鼠标。先松 ⇧ 可取消。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let issue = session.issue {
                Label(issue, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            } else if session.enabled && trusted {
                Text("若系统平铺也已开启，请在碰到屏幕边缘前松手。可用“还原窗口”撤回。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            DisclosureGroup("自定边角区域", isExpanded: $expanded) {
                if expanded { WindowSnapAreaEditor(presets: presets) }
            }
        }
        .padding(14).toolSurface(radius: 16)
        .onAppear { session.refresh() }
        .onChange(of: trusted) { session.refresh() }
    }
}

// MARK: - 展开才读取绑定。网格保存、替换和删除会改变上层提供的预设清单。
private struct WindowSnapAreaEditor: View {
    let presets: [WindowPreset]
    private let store = WindowPresetStore()
    @State private var bindings: WindowSnapBinding.Map?
    @State private var warning: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let bindings {
                WindowSnapAreaGrid(presets: presets, bindings: bindings) { next in
                    do {
                        try store.saveBindings(next, replacing: bindings)
                        self.bindings = next
                        warning = nil
                    } catch { load(message: error.localizedDescription) }
                }
            }
            if let warning {
                HStack {
                    Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    Button("重新读取") { load() }
                }
            }
        }
        .padding(.top, 8)
        .onChange(of: presets, initial: true) { load() }
    }

    private func load(message: String? = nil) {
        do {
            bindings = try store.bindings()
            warning = message
        } catch {
            bindings = nil
            warning = error.localizedDescription
        }
    }
}

struct WindowSnapAreaGrid: View {
    let presets: [WindowPreset]
    let bindings: WindowSnapBinding.Map
    let update: (WindowSnapBinding.Map) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    area(.tileTopLeft, "左上角")
                    area(.tileTop, "上边")
                    area(.tileTopRight, "右上角")
                }
                GridRow {
                    area(.tileLeft, "左边")
                    Button("恢复默认", systemImage: "arrow.counterclockwise") { update([:]) }
                        .disabled(bindings.isEmpty)
                        .help("恢复八个边角的默认布局，保留网格预设")
                    area(.tileRight, "右边")
                }
                GridRow {
                    area(.tileBottomLeft, "左下角")
                    area(.tileBottom, "下边")
                    area(.tileBottomRight, "右下角")
                }
            }
            Text("在“网格分屏”保存选区后，可在这里选择。替换预设会更新对应区域，删除预设会关闭对应区域。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func area(_ tile: WindowTile, _ name: String) -> some View {
        let current = bindings[tile]
        let sample = CGRect(x: 0, y: 0, width: 36, height: 22)
        let region: CGRect?
        let title: String
        switch current {
        case .disabled: (region, title) = (nil, "关闭")
        case .preset(let saved): (region, title) = (saved.grid.region(in: sample, gap: 0), saved.name)
        case nil: (region, title) = (tile.region(in: sample, window: sample, gap: 0), "默认布局")
        }
        func choose(_ binding: WindowSnapBinding?) {
            var next = bindings
            next[tile] = binding
            update(next)
        }
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Group {
                    if let region { RegionPreview(region: region) }
                    else { Image(systemName: "nosign").foregroundStyle(.secondary) }
                }
                .frame(width: sample.width, height: sample.height)
                Text(name).font(.callout.weight(.medium))
            }
            Menu {
                Button("默认布局") { choose(nil) }
                Button("关闭") { choose(.disabled) }
                if !presets.isEmpty {
                    Section("网格预设") {
                        ForEach(presets) { saved in
                            Button { choose(.preset(saved)) } label: { Text(verbatim: saved.name) }
                        }
                    }
                }
            } label: {
                Text(verbatim: title).lineLimit(1).truncationMode(.middle)
            }
            .accessibilityLabel("\(name)，\(title)").help("\(name) · \(title)")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(9)
        .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - 预览只需要应用名称。色块按最近两款应用的顺序排列，点击后才访问窗口。
struct WindowPairPicker: View {
    let names: (first: String, second: String)?
    let ready: Bool
    let apply: (WindowPairAction) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("双窗分屏", systemImage: "rectangle.split.2x1").font(.headline)
            if let names {
                HStack(spacing: 18) {
                    app(names.first, number: 1, color: .accentColor)
                    app(names.second, number: 2, color: .orange)
                }
                HStack(spacing: 8) {
                    ForEach(WindowPairAction.allCases, id: \.self) { action in
                        Button { apply(action) } label: { preview(action) }
                            .buttonStyle(.plain)
                            .disabled(!ready)
                            .accessibilityLabel(action.title)
                    }
                }
                Text("按第一扇窗口所在屏幕排列。交换位置会互换两窗的位置与大小。")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text(WindowPairAction.hint).font(.callout).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(13)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 13))
    }

    private func app(_ name: String, number: Int, color: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "\(number).circle.fill").foregroundStyle(color)
            Text(verbatim: name).lineLimit(1).truncationMode(.middle)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("第 \(number) 扇窗口，\(name)")
    }

    private func preview(_ action: WindowPairAction) -> some View {
        let area = CGRect(x: 0, y: 0, width: 52, height: 32)
        return VStack(spacing: 6) {
            ZStack {
                if let frames = action.regions(in: area, gap: 2) {
                    block(frames.first, number: 1, color: .accentColor)
                    block(frames.second, number: 2, color: .orange)
                } else {
                    Image(systemName: action == .swap ? "arrow.left.arrow.right" : "arrow.uturn.backward")
                        .font(.title2).foregroundStyle(.tint)
                }
            }
            .frame(width: area.width, height: area.height)
            Text(action.title).font(.callout.weight(.medium)).lineLimit(1)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 9)
        .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
    }

    private func block(_ rect: CGRect, number: Int, color: Color) -> some View {
        RoundedRectangle(cornerRadius: 3).fill(color.opacity(0.23))
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(color.opacity(0.85)))
            .overlay(Text("\(number)").font(.caption2.weight(.semibold)))
            .frame(width: rect.width, height: rect.height)
            .position(x: rect.midX, y: rect.midY)
    }
}

// MARK: - 拖动只更新临时高亮。抬起指针后才保留选区，取消手势则回到上次选择。
private struct WindowGridPicker: View {
    private enum Confirmation {
        case replace(WindowPreset, with: WindowPreset)
        case remove(WindowPreset)
    }

    let ready: Bool
    let apply: (WindowGrid) -> Void
    let applyPreset: (WindowPreset) -> Void
    private let store = WindowPresetStore()
    @State private var columns = 6
    @State private var rows = 4
    @State private var selection: WindowGrid?
    @GestureState private var dragging: WindowGrid?
    @State private var name = ""
    @Binding var presets: [WindowPreset]
    @State private var pending: Confirmation?
    @State private var warning: String?
    @State private var unreadable = false

    private var summary: String {
        (dragging ?? selection)?.summary ?? "单击选一格，拖动选多格。"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            grid
            if let warning {
                HStack {
                    Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    if unreadable { Button("重新读取") { load() } }
                }
            }
            if !presets.isEmpty {
                Text("我的分屏预设").font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 196), spacing: 10)], spacing: 8) {
                    ForEach(presets) { preset in presetRow(preset) }
                }
            }
        }
        .onAppear { load() }
        .confirmationDialog("确认更改分屏预设？", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        ), titleVisibility: .visible, presenting: pending) { action in
            switch action {
            case let .replace(previous, candidate):
                Button("替换“\(previous.name)”", role: .destructive) {
                    perform { try save(candidate, replacing: previous) }
                }
            case let .remove(preset):
                Button("删除“\(preset.name)”", role: .destructive) {
                    perform { presets = try store.remove(preset) }
                }
            }
            Button("取消", role: .cancel) {}
        }
    }

    private var grid: some View {
        DisclosureGroup {
            VStack(spacing: 10) {
                HStack(spacing: 18) {
                    Stepper("\(columns) 列", value: $columns, in: WindowGrid.limits).fixedSize()
                    Stepper("\(rows) 行", value: $rows, in: WindowGrid.limits).fixedSize()
                    Spacer()
                    Text(summary).font(.callout).foregroundStyle(.secondary)
                }
                .monospacedDigit()
                GeometryReader { proxy in
                    canvas(dragging ?? selection)
                        .contentShape(Rectangle())
                        .gesture(drag(in: proxy.size))
                        .accessibilityLabel("网格选区")
                        .accessibilityValue(summary)
                }
                .frame(height: 204)
                HStack {
                    TextField("分屏预设名称", text: $name)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { requestSave() }
                        .disabled(unreadable)
                    Button("保存选区") { requestSave() }.disabled(!canSave)
                    Spacer()
                    Button("放入选区") {
                        if let selection { apply(selection) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!ready || selection == nil || dragging != nil)
                }
                Text("预设只保存网格和选区。套用时使用当前窗口间距。")
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 10)
        } label: {
            Label("网格分屏", systemImage: "square.grid.3x3").font(.headline)
        }
        .padding(13)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 13))
        .onChange(of: columns) { selection = nil }
        .onChange(of: rows) { selection = nil }
    }

    private func presetRow(_ preset: WindowPreset) -> some View {
        let area = CGRect(x: 0, y: 0, width: 42, height: 26)
        return HStack(spacing: 8) {
            Button {
                applyPreset(preset)
            } label: {
                HStack(spacing: 10) {
                    if let rect = preset.grid.target(for: area, screens: [area], gap: 0) {
                        RegionPreview(region: rect).frame(width: area.width, height: area.height)
                    }
                    Text(verbatim: preset.name).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!ready)
            .help("套用“\(preset.name)” · \(preset.summary)")
            Button("删除“\(preset.name)”", systemImage: "trash", role: .destructive) {
                pending = .remove(preset)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("删除“\(preset.name)”")
        }
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 11))
    }

    private var canSave: Bool {
        !unreadable && selection != nil && dragging == nil && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func requestSave() {
        guard canSave, let selection else { return }
        perform {
            let candidate = try WindowPreset(name: name, grid: selection)
            if let previous = presets.first(where: { $0.id == candidate.id }) {
                pending = .replace(previous, with: candidate)
            } else {
                try save(candidate, replacing: nil)
            }
        }
    }

    private func save(_ preset: WindowPreset, replacing previous: WindowPreset?) throws {
        presets = try store.save(preset, replacing: previous)
        name = ""
    }

    private func load() {
        do {
            presets = try store.read()
            unreadable = false
            warning = nil
        } catch {
            presets = []
            unreadable = true
            warning = error.localizedDescription
        }
    }

    private func perform(_ action: () throws -> Void) {
        warning = nil
        do { try action() } catch {
            load()
            if !unreadable { warning = error.localizedDescription }
        }
    }

    private func drag(in size: CGSize) -> some Gesture {
        func region(_ value: DragGesture.Value) -> WindowGrid? {
            WindowGrid(columns: columns, rows: rows, from: value.startLocation, to: value.location, in: size)
        }
        return DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .updating($dragging) { value, state, _ in state = region(value) }
            .onEnded { value in selection = region(value) }
    }

    private func canvas(_ region: WindowGrid?) -> some View {
        Canvas { context, size in
            let width = size.width / CGFloat(columns), height = size.height / CGFloat(rows)
            for row in 0..<rows {
                for column in 0..<columns {
                    let rect = CGRect(x: CGFloat(column) * width, y: CGFloat(row) * height, width: width, height: height)
                    let cell = Path(roundedRect: rect.insetBy(dx: 2, dy: 2), cornerRadius: 4)
                    context.fill(cell, with: .color(.primary.opacity(0.08)))
                }
            }
            if let region {
                let rect = CGRect(x: CGFloat(region.across.lowerBound) * width, y: CGFloat(region.down.lowerBound) * height,
                                  width: CGFloat(region.across.count) * width, height: CGFloat(region.down.count) * height)
                let outline = Path(roundedRect: rect.insetBy(dx: 2, dy: 2), cornerRadius: 5)
                context.fill(outline, with: .color(.accentColor.opacity(0.32)))
                context.stroke(outline, with: .color(.accentColor), lineWidth: 2)
            }
        }
    }
}

private struct RegionPreview: View {
    let region: CGRect

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5).fill(.tint.opacity(0.09))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(.tint.opacity(0.52), lineWidth: 1))
            RoundedRectangle(cornerRadius: 3).fill(Color.accentColor.gradient)
                .frame(width: region.width, height: region.height).position(x: region.midX, y: region.midY)
        }
    }
}

private struct TilePreview: View {
    let tile: WindowTile
    @State private var hover = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        let area = CGRect(x: 0, y: 0, width: 52, height: 32)
        let example = CGRect(x: 0, y: 0, width: 30, height: 21)
        VStack(spacing: 7) {
            ZStack {
                if let box = tile.region(in: area, window: example, gap: 2) {
                    RegionPreview(region: box)
                } else {
                    Image(systemName: tile == .tileRestore ? "arrow.uturn.backward" :
                            (tile == .tilePrevious ? "arrow.left.to.line" : "arrow.right.to.line"))
                        .font(.title2).foregroundStyle(Color.accentColor)
                }
            }
            .frame(width: area.width, height: area.height)
            Text(tile.title).lineLimit(1).font(.callout.weight(.medium))
        }
        .frame(maxWidth: .infinity).padding(.vertical, 11)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(hover && enabled ? Color.accentColor :
                    Color.primary.opacity(0.09), lineWidth: 1))
        .contentShape(Rectangle()).onHover { hover = $0 }
    }
}
