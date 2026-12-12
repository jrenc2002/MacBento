/**
 * [INPUT]: 依赖 LayoutSession 的在线屏幕和布局草稿，AppStorage 保存命名布局。
 * [OUTPUT]: LayoutPanel 提供可拖动的屏幕排列、主屏选择、镜像和预设保护。
 * [POS]: Layout 的 SwiftUI 入口。手势只改草稿，底栏提供试用和保护停用操作。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
struct LayoutPanel: View {
    @ObservedObject private var session = LayoutSession.shared
    @AppStorage(LayoutPreset.storageKey) private var saved = Data()
    @State private var name = ""

    private var draft: LayoutDraft { session.draft }
    private var presets: [LayoutPreset] { (try? JSONDecoder().decode([LayoutPreset].self, from: saved)) ?? [] }
    private var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Form {
            if draft.screens.isEmpty {
                ContentUnavailableView("未发现在线显示器", systemImage: "display")
            } else {
                Section {
                    LayoutCanvas(draft: $session.draft)
                        .frame(height: 200)
                    Picker("主显示器", selection: Binding(get: { draft.main }, set: { session.draft.makeMain($0) })) {
                        ForEach(draft.desktops) { screen in
                            Text(label(screen)).tag(screen.id)
                        }
                    }
                    .disabled(draft.desktops.count < 2)
                } header: {
                    Text("排列显示器")
                } footer: {
                    Text(draft.screens.count == 1
                         ? "连接第二台显示器或创建虚拟屏，即可调整位置与镜像。"
                         : "拖动屏幕以排列，松开时自动对齐边缘。白条标记主显示器。")
                }
                if draft.screens.count > 1 {
                    Section("扩展与镜像") {
                        ForEach(draft.screens) { screen in
                            mirrorPicker(screen)
                        }
                    }
                }
                presetSection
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
        }
        .formStyle(.grouped)
        .disabled(session.deadline != nil)
        .safeAreaInset(edge: .bottom) { controls }
        .onAppear { session.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            session.refresh()
        }
    }

    private func label(_ screen: LayoutScreen) -> String {
        let number = (draft.screens.firstIndex { $0.id == screen.id } ?? 0) + 1
        return "\(number) · \(screen.name)"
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

    private var presetSection: some View {
        Section {
            HStack {
                TextField("布局名称", text: $name)
                Button("保存布局") {
                    guard let preset = LayoutPreset(name: cleanName, draft: draft) else {
                        session.message = "无法唯一识别每台显示器。"
                        return
                    }
                    save(presets + [preset])
                    name = ""
                }
                .disabled(cleanName.isEmpty || presets.contains { $0.name == cleanName })
            }
            ForEach(presets) { preset in
                HStack {
                    Text(preset.name)
                    Spacer()
                    if let restored = preset.restoring(on: draft) {
                        Button("载入") { session.draft = restored }
                    } else {
                        Text("显示器不匹配").foregroundStyle(.secondary)
                    }
                    Button("删除布局", systemImage: "trash", role: .destructive) {
                        save(presets.filter { $0.id != preset.id })
                    }
                    .labelStyle(.iconOnly)
                }
            }
        } header: {
            Text("已存布局")
        } footer: {
            Text("保存当前草稿中的位置、主屏和镜像。载入后点“试用布局”查看效果。")
        }
    }

    private func save(_ presets: [LayoutPreset]) {
        do {
            saved = try JSONEncoder().encode(presets)
            if let selected = session.protectedPreset, !presets.contains(where: { $0.id == selected.id }) {
                session.disableProtection()
            }
        }
        catch { session.message = error.localizedDescription }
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

// ---- 始终按拖动前的比例换算，松开后才缩放画布 ----
private struct LayoutCanvas: View {
    @Binding var draft: LayoutDraft
    @GestureState private var moving: (id: CGDirectDisplayID, delta: CGSize)?

    var body: some View {
        GeometryReader { proxy in
            let area = draft.desktops.reduce(CGRect.null) { $0.union($1.frame) }
            let scale = max(0.001, min((proxy.size.width - 40) / max(1, area.width),
                                       (proxy.size.height - 28) / max(1, area.height)))
            ForEach(draft.desktops) { screen in
                let frame = screen.frame
                let active = moving?.id == screen.id
                tile(screen, width: frame.width * scale, height: frame.height * scale)
                    .position(x: proxy.size.width / 2 + (frame.midX - area.midX) * scale,
                              y: proxy.size.height / 2 + (frame.midY - area.midY) * scale)
                    .offset(active ? moving?.delta ?? .zero : .zero)
                    .zIndex(active ? 1 : 0)
                    .gesture(drag(screen, scale: scale), isEnabled: draft.desktops.count > 1)
            }
        }
        .clipped()
    }

    private func tile(_ screen: LayoutScreen, width: CGFloat, height: CGFloat) -> some View {
        let number = (draft.screens.firstIndex { $0.id == screen.id } ?? 0) + 1
        return RoundedRectangle(cornerRadius: 7)
            .fill(Color.accentColor.gradient)
            .overlay(alignment: .top) {
                if screen.id == draft.main {
                    Capsule().fill(.white).frame(height: 4).padding(5)
                }
            }
            .overlay {
                VStack(spacing: 3) {
                    Text("\(number)").font(.headline)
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

    private func drag(_ screen: LayoutScreen, scale: CGFloat) -> some Gesture {
        DragGesture(coordinateSpace: .global)
            .updating($moving) { value, state, _ in state = (screen.id, value.translation) }
            .onEnded { value in
                let point = CGPoint(x: screen.frame.minX + value.translation.width / scale,
                                    y: screen.frame.minY + value.translation.height / scale)
                withAnimation(.snappy) { draft.move(screen.id, to: point, tolerance: 8 / scale) }
            }
    }
}
