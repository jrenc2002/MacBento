/**
 * [INPUT]: LayoutSession 提供屏幕与草稿。LayoutAlignmentControls 预览精确贴边。LayoutPreset.Edit 核对原存档。
 * [OUTPUT]: LayoutPanel 提供拖动、参照屏对齐、主屏、镜像、保护和试用。LayoutPresetRow 显示缩略图与镜像来源，提交载入、重命名和删除请求。
 * [POS]: Layout 的 SwiftUI 入口。手势只改草稿，底栏提供试用和保护停用操作。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
struct LayoutPanel: View {
    @ObservedObject private var session: LayoutSession
    @StateObject private var identification = LayoutIdentification()
    @State private var grid: LayoutGrid
    @AppStorage(LayoutPreset.storageKey) private var saved: Data?
    @State private var name = ""

    init(session: LayoutSession? = nil, grid: LayoutGrid = .off) {
        self.session = session ?? LayoutSession.shared
        _grid = State(initialValue: grid)
    }

    private var draft: LayoutDraft { session.draft }
    private var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Form {
            if draft.screens.isEmpty {
                ContentUnavailableView("未发现在线显示器", systemImage: "display")
            } else {
                Section {
                    LayoutCanvas(draft: $session.draft, grid: grid) {
                        identification.show(draft, only: $0)
                    }
                    .frame(height: 200)
                    HStack {
                        Button("识别显示器", systemImage: "number.square") { identification.show(draft) }
                            .help("在每个桌面显示编号和名称，3 秒后隐藏")
                        Spacer()
                        if draft.desktops.count > 1 {
                            Picker("网格吸附", selection: $grid) {
                                ForEach(LayoutGrid.allCases, id: \.self) { step in
                                    Text(step == .off ? "关闭" : "\(step.rawValue) 点").tag(step)
                                }
                            }
                            .fixedSize()
                        }
                    }
                    if let warning = identification.warning {
                        Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                    Picker("主显示器", selection: Binding(get: { draft.main }, set: { session.draft.makeMain($0) })) {
                        ForEach(draft.desktops) { screen in
                            Text(label(screen)).tag(screen.id)
                        }
                    }
                    .disabled(draft.desktops.count < 2)
                    if draft.desktops.count > 1 {
                        DisclosureGroup("参照屏对齐") {
                            LayoutAlignmentControls(draft: $session.draft)
                                .id(draft.desktops.map(\.uuid))
                        }
                    }
                } header: {
                    Text("排列显示器")
                } footer: {
                    if draft.desktops.count > 1 {
                        Text("白条标记主屏。拖动时优先对齐边缘或中心。按住 ⇧ 暂停吸附，松开后仍会贴边。按住 ⌥ 点按可识别单屏。")
                    } else if draft.screens.count > 1 {
                        Text("镜像副屏与来源共用桌面和编号提示。改为扩展显示后即可拖动排列。")
                    } else {
                        Text("连接第二台显示器或创建虚拟屏，即可调整位置与镜像。")
                    }
                }
                if draft.screens.count > 1 {
                    Section("扩展与镜像") {
                        ForEach(draft.screens) { screen in
                            mirrorPicker(screen)
                        }
                    }
                }
                if let presets = LayoutPreset.decode(saved) {
                    presetSection(presets)
                } else {
                    Section("已存布局") {
                        Label("无法读取已存布局。原记录已保留。", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .disabled(session.deadline != nil)
        .safeAreaInset(edge: .bottom) { controls }
        .onAppear { session.refresh() }
        .onDisappear { identification.hide() }
        .onChange(of: session.deadline) { _, _ in identification.hide() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            identification.hide()
            session.refresh()
        }
    }

    @ViewBuilder private func protectionSection(_ presets: [LayoutPreset]) -> some View {
        if !presets.isEmpty {
            Section {
                Picker("保护布局", selection: Binding<UUID?>(
                    get: { session.protectedPreset?.id },
                    set: { id in
                        if let preset = presets.first(where: { $0.id == id }) {
                            session.protect(preset)
                        } else {
                            session.disableProtection()
                        }
                    }
                )) {
                    Text("关闭").tag(nil as UUID?)
                    ForEach(presets) { preset in
                        Text(preset.name).tag(Optional(preset.id))
                    }
                }
                .disabled(session.modified)
            } footer: {
                Text("屏幕变化或唤醒后，仅在设备完全匹配时试用已存布局。15 秒内未确认将还原并停用保护。按住 ⌥ 启动也可停用。")
            }
        }
    }

    private func label(_ screen: LayoutScreen) -> String {
        "\(draft.number(screen)) · \(screen.name)"
    }

    @ViewBuilder private func mirrorPicker(_ screen: LayoutScreen) -> some View {
        if draft.canMirror(screen.id) {
            Picker(label(screen), selection: Binding(
                get: { screen.mirror ?? 0 },
                set: { session.draft.mirror(screen.id, from: $0 == 0 ? nil : $0) }
            )) {
                Text("扩展显示").tag(CGDirectDisplayID(0))
                ForEach(draft.desktops.filter { $0.id != screen.id }) { source in
                    Text("镜像 \(label(source))").tag(source.id)
                }
            }
        } else {
            LabeledContent(label(screen)) {
                if screen.id == draft.main { Text("主显示器") }
                else if screen.locked { Text("固定镜像") }
                else { Text("镜像来源") }
            }
        }
    }

    @ViewBuilder private func presetSection(_ presets: [LayoutPreset]) -> some View {
        Section {
            HStack {
                TextField("布局名称", text: $name)
                Button("保存布局") {
                    guard let preset = LayoutPreset(name: cleanName, draft: draft) else {
                        session.message = "无法唯一识别每台显示器。"
                        return
                    }
                    if save(.add(preset)) { name = "" }
                }
                .disabled(cleanName.isEmpty || presets.contains { $0.name == cleanName })
            }
            ForEach(presets) { preset in
                LayoutPresetRow(preset: preset, draft: draft,
                                load: { session.loadDraft(preset) }, edit: { _ = save($0) })
            }
        } header: {
            Text("已存布局")
        } footer: {
            Text("缩略图使用当前桌面尺寸。载入只更新草稿中的位置、主屏和镜像。点“试用布局”才会切换。")
        }
        protectionSection(presets)
    }

    private func save(_ edit: LayoutPreset.Edit) -> Bool {
        guard session.deadline == nil else { return false }
        guard let current = LayoutPreset.decode(saved), let presets = edit.applying(to: current) else {
            session.message = "布局名重复或记录已变化，请重新核对。"
            return false
        }
        do {
            saved = try JSONEncoder().encode(presets)
            session.updateProtection(afterEditing: presets)
            session.message = nil
            return true
        } catch {
            session.message = error.localizedDescription
            return false
        }
    }

    private var controls: some View {
        VStack(alignment: .leading) {
            if let message = session.message {
                Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            HStack {
                if let deadline = session.deadline {
                    Text("将在 \(deadline, style: .timer) 后还原").monospacedDigit()
                    Spacer()
                    Button(session.automatic ? "还原并停用" : "还原") { session.finish(keep: false) }
                    Button("保留至注销") { session.finish(keep: true) }.buttonStyle(.borderedProminent)
                } else {
                    Button(session.modified ? "放弃更改" : "重新读取") { session.refresh(discard: true) }
                    if session.protectedPreset != nil {
                        Button("停用保护") { session.disableProtection() }
                    }
                    Spacer()
                    Button(session.protectedPreset == nil ? "试用布局" : "停用保护并试用") { session.preview() }
                        .buttonStyle(.borderedProminent)
                        .disabled(!session.modified || !draft.isValid)
                }
            }
        }
        .padding()
        .background(.bar)
    }
}

// ---- 名称修改与删除分别确认。保存时再用最初选中的记录核对存档。 ----
struct LayoutPresetRow: View {
    let preset: LayoutPreset
    let draft: LayoutDraft
    let load: () -> Void
    let edit: (LayoutPreset.Edit) -> Void
    @State private var changing: LayoutPreset?
    @State private var deleting: LayoutPreset?
    @State private var newName = ""

    var body: some View {
        let restored = preset.restoring(on: draft)
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        HStack(spacing: 12) {
            if let restored {
                LayoutPreview(draft: restored).frame(width: 122, height: 68)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(preset.name).lineLimit(1).help(preset.name)
                Text(restored.map(summary) ?? "显示器不匹配")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if restored != nil {
                Button(restored == draft ? "已载入" : "载入草稿", action: load)
                    .disabled(restored == draft)
            }
            Menu("编辑布局", systemImage: "ellipsis.circle") {
                Button("重命名布局…") {
                    newName = preset.name
                    changing = preset
                }
                Button("删除布局…", role: .destructive) { deleting = preset }
            }
            .labelStyle(.iconOnly)
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .alert("重命名布局", isPresented: isPresenting($changing), presenting: changing) { record in
            TextField("布局名称", text: $newName)
            Button("取消", role: .cancel) {}
            Button("保存") { edit(.rename(record, trimmed)) }
                .disabled(trimmed.isEmpty || trimmed == record.name)
        }
        .confirmationDialog("删除布局？", isPresented: isPresenting($deleting), presenting: deleting) { record in
            Button("删除“\(record.name)”", role: .destructive) { edit(.remove(record)) }
            Button("取消", role: .cancel) {}
        } message: { _ in
            Text("若该布局受保护，删除时会同时停用保护。")
        }
    }

    private func isPresenting(_ record: Binding<LayoutPreset?>) -> Binding<Bool> {
        Binding(get: { record.wrappedValue != nil }, set: { if !$0 { record.wrappedValue = nil } })
    }

    private func summary(_ restored: LayoutDraft) -> String {
        var parts = ["\(restored.desktops.count) 个桌面"]
        for screen in restored.screens {
            if screen.id == restored.main { parts.append("主屏 \(restored.number(screen))") }
            if let source = restored.screens.first(where: { $0.id == screen.mirror }) {
                parts.append("\(restored.number(screen)) 镜像 \(restored.number(source))")
            }
        }
        return parts.joined(separator: " · ")
    }
}

// ---- 始终按拖动前的比例换算，松开后才缩放画布 ----
private struct LayoutCanvas: View {
    @Binding var draft: LayoutDraft
    let grid: LayoutGrid
    let identify: (CGDirectDisplayID) -> Void

    private struct Move {
        let id: CGDirectDisplayID
        let delta: CGSize
        let preview: LayoutPlacement?
    }

    @GestureState private var moving: Move?

    var body: some View {
        GeometryReader { proxy in
            let screens = draft.desktops
            let map = LayoutProjection(desktops: screens, size: proxy.size)
            if grid != .off && screens.count > 1 {
                gridLines(map)
            }
            ForEach(screens) { screen in
                let frame = map.canvas(screen.frame)
                let active = moving?.id == screen.id
                tile(screen, width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
                    .offset(active ? moving?.delta ?? .zero : .zero)
                    .opacity(active ? 0.6 : 1)
                    .zIndex(active ? 1 : 0)
                    .gesture(drag(screen, map: map), isEnabled: screens.count > 1)
                    .simultaneousGesture(TapGesture().modifiers(.option).onEnded { _ in identify(screen.id) })
                    .accessibilityAction(named: Text("识别显示器")) { identify(screen.id) }
            }
            if let preview = moving?.preview {
                LayoutGuideLines(map: map, placement: preview)
                    .allowsHitTesting(false)
                    .zIndex(2)
            }
        }
        .clipped()
    }

    private func gridLines(_ map: LayoutProjection) -> some View {
        Canvas { context, size in
            let step = CGFloat(grid.rawValue) * map.scale
            guard step > 0 else { return }
            // 缩小时只画主网格，落点仍按所选步长换算。
            let gap = step * (6 / step).rounded(.up)
            var path = Path()
            let x0 = map.zero.x.truncatingRemainder(dividingBy: gap)
            let y0 = map.zero.y.truncatingRemainder(dividingBy: gap)
            for x in stride(from: x0, through: size.width, by: gap) {
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
            }
            for y in stride(from: y0, through: size.height, by: gap) {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(path, with: .color(.secondary.opacity(0.18)), lineWidth: 0.5)
        }
        .allowsHitTesting(false)
    }

    private func tile(_ screen: LayoutScreen, width: CGFloat, height: CGFloat) -> some View {
        let number = draft.number(screen)
        let mirrored = draft.screens.contains { $0.mirror == screen.id }
        return RoundedRectangle(cornerRadius: 7)
            .fill(Color.accentColor.gradient)
            .overlay(alignment: .top) {
                if screen.id == draft.main {
                    Capsule().fill(.white).frame(height: 4).padding(5)
                }
            }
            .overlay {
                VStack(spacing: 3) {
                    HStack(spacing: 4) {
                        Text("\(number)").font(.headline)
                        if mirrored && width > 50 { Image(systemName: "rectangle.on.rectangle").font(.caption) }
                    }
                    if width > 85 && height > 60 {
                        Text(screen.name).lineLimit(1).font(.caption)
                    }
                }
                .foregroundStyle(.white)
                .padding(6)
            }
            .frame(width: max(1, width - 4), height: max(1, height - 4))
            .help("\(screen.name) · \(Int(screen.frame.width)) × \(Int(screen.frame.height))")
            .accessibilityLabel("\(number) · \(screen.name)")
    }

    private func drag(_ screen: LayoutScreen, map: LayoutProjection) -> some Gesture {
        func options() -> (tolerance: CGFloat, grid: LayoutGrid) {
            NSEvent.modifierFlags.contains(.shift) ? (0, .off) : (8 / map.scale, grid)
        }
        return DragGesture(coordinateSpace: .global)
            .updating($moving) { value, state, _ in
                let point = map.target(screen, delta: value.translation)
                let settings = options()
                let preview = draft.placement(screen.id, to: point, tolerance: settings.tolerance, grid: settings.grid)
                state = Move(id: screen.id, delta: value.translation, preview: preview)
            }
            .onEnded { value in
                guard draft.desktops.contains(screen) else { return }
                let point = map.target(screen, delta: value.translation)
                let settings = options()
                withAnimation(.snappy) {
                    draft.move(screen.id, to: point, tolerance: settings.tolerance, grid: settings.grid)
                }
            }
    }
}

// ---- 虚线框标记松手后的草稿位置。实线沿匹配的边缘或中心延伸。 ----
struct LayoutGuideLines: View {
    let map: LayoutProjection
    let placement: LayoutPlacement

    var body: some View {
        Canvas { context, _ in
            let frame = map.canvas(placement.frame)
            let bounds = frame.union(map.canvas(placement.peer)).insetBy(dx: -10, dy: -10)
            let outline = Path(roundedRect: frame, cornerRadius: 7)
            context.fill(outline, with: .color(.accentColor.opacity(0.13)))
            context.stroke(outline, with: .color(.primary), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            var lines = Path()
            if let column = placement.vertical {
                let x = map.zero.x + column * map.scale
                lines.move(to: CGPoint(x: x, y: bounds.minY))
                lines.addLine(to: CGPoint(x: x, y: bounds.maxY))
            }
            if let row = placement.horizontal {
                let y = map.zero.y + row * map.scale
                lines.move(to: CGPoint(x: bounds.minX, y: y))
                lines.addLine(to: CGPoint(x: bounds.maxX, y: y))
            }
            context.stroke(lines, with: .color(.black.opacity(0.5)), lineWidth: 2.5)
            context.stroke(lines, with: .color(.yellow), lineWidth: 1.5)
        }
    }
}
