/**
 * [INPUT]: DisplayInfo 提供可用模式。ScalePresentation 按缩放范围计算档位和比例。Workspace 保存收藏并发起试用。
 * [OUTPUT]: ScaleControls 按屏保存单位和滑块范围，用通栏滑块对齐两端提示，提供精确选择、筛选、五个可指定的收藏位和分辨率和刷新率保护。画面保护分列在高级页。Dimmer 提供分组调光。
 * [POS]: 详情页与菜单共享模式列表和试用计时。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct Dimmer: View {
    @EnvironmentObject var workspace: Workspace
    @ObservedObject private var color = ColorController.shared
    let screen: DisplayInfo

    var body: some View {
        let value = Binding(get: { color.brightness(for: screen.id) }, set: { workspace.dim(screen, to: $0) })
        HStack(spacing: 10) {
            Image(systemName: "sun.min").foregroundStyle(.secondary)
            Slider(value: value).accessibilityLabel("软件亮度")
            Image(systemName: "sun.max.fill").foregroundStyle(.secondary)
            Text(value.wrappedValue.formatted(.percent.precision(.fractionLength(0))))
                .monospacedDigit().frame(width: 42, alignment: .trailing)
        }
    }
}

struct ScaleControls: View {
    @EnvironmentObject var workspace: Workspace
    @State private var browsing = false
    @AppStorage private var unit: ScaleUnit
    @AppStorage private var rangeData: Data?
    let screen: DisplayInfo

    init(screen: DisplayInfo) {
        self.screen = screen
        _rangeData = AppStorage(ScaleLimits.key(screen.uuid))
        _unit = AppStorage(wrappedValue: .dimensions, ScaleUnit.key(screen.uuid))
    }

    var body: some View {
        let favorites = workspace.favorites[screen.uuid] ?? []
        let saved = screen.modes.filter { favorites.contains($0.id) }
        let choices = screen.choices
        let selection = Binding(get: { screen.current }, set: { workspace.trial.preview($0, on: screen) })
        let limits = ScaleLimits.decode(rangeData)
        let scale = ScalePresentation(screen, unit: unit, limits: limits)
        let steps = scale.modes
        if steps.count > 1 {
            HStack {
                Picker("显示单位", selection: $unit) {
                    ForEach(ScaleUnit.allCases, id: \.self) { Text($0.title).tag($0) }
                }.fixedSize()
                Spacer()
                if let value = scale.percentage(screen.current) {
                    Text(value).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            VStack(spacing: 8) {
                ScaleStrip(modes: steps, selection: selection)
                ScaleSlider(scale: scale, selection: selection)
                    .id(screen.current.id + unit.rawValue).id(limits)
                if unit != .dimensions, scale.reference > 0 {
                    Text(explanation(scale))
                        .font(.caption).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }.padding(.vertical, 5)
        }
        ScaleBoundsEditor(screen: screen, data: $rangeData)
        HStack {
            Picker("分辨率", selection: selection) {
                ForEach(choices) { mode in Text(mode.title).tag(mode) }
            }
            Button { workspace.toggleFavorite(screen) } label: {
                Image(systemName: favorites.contains(screen.current.id) ? "star.fill" : "star")
                    .foregroundStyle(favorites.contains(screen.current.id) ? Color.orange : Color.secondary)
            }
            .buttonStyle(.plain).help("收藏或取消收藏当前模式")
            .accessibilityLabel(favorites.contains(screen.current.id) ? "取消收藏当前模式" : "收藏当前模式")
            Button("浏览模式…", systemImage: "line.3.horizontal.decrease.circle") { browsing = true }
                .help("按分辨率、像素密度、宽高比和刷新率查找模式")
        }
        .sheet(isPresented: $browsing) {
            ModeBrowser(displayUUID: screen.uuid, trial: workspace.trial)
        }
        Picker("刷新率", selection: selection) {
            ForEach(screen.rates) { mode in Text(mode.rate).tag(mode) }
        }.disabled(screen.rates.count < 2)
        ModeProtectionControls(screen: screen, trial: workspace.trial)
        if !saved.isEmpty {
            Menu {
                ForEach(saved) { mode in
                    Button(mode.title + " · " + mode.rate) { selection.wrappedValue = mode }
                }
            } label: { Label("收藏的模式", systemImage: "star") }
        }
        if !favorites.isEmpty {
            DisclosureGroup("分辨率收藏快捷键") {
                ForEach(ModeSlots.range, id: \.self) { slot in
                    ModeSlotPicker(uuid: screen.uuid, slot: slot, modes: saved)
                }
                Text("先收藏模式，再给它指定编号。在“快捷键与启动”中绑键，按键时试用指针所在屏幕的收藏。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func explanation(_ scale: ScalePresentation) -> String {
        let basis = scale.estimated ? "可用档位估算" : (unit == .desktop ? "默认桌面" : "原生面板")
        let direction = unit == .desktop ? "比例越大，空间越多。" : "放大率越高，文字越大。"
        let detail = scale.showsPercentage ? "" : " 全部可用档位少于 12 档，滑块仍显示分辨率。"
        return "100% 依据\(basis)宽度 \(scale.reference)。\(direction)\(detail)"
    }
}

private struct ScaleSlider: View {
    let scale: ScalePresentation
    private var modes: [DisplayMode] { scale.modes }
    @Binding var selection: DisplayMode
    @State private var draft: DisplayMode?

    var body: some View {
        let value = Binding<Double>(get: {
            Double(modes.firstIndex(of: draft ?? selection) ?? 0)
        }, set: { position in
            let index = Int(position.rounded())
            if modes.indices.contains(index) { draft = modes[index] }
        })
        let shown = draft ?? selection
        VStack(spacing: 3) {
            Slider(value: value, in: 0...Double(modes.count - 1), step: 1) { editing in
                guard !editing, let requested = draft else { return }
                draft = nil
                if modes.contains(requested) { selection = requested }
            }
            .labelsHidden()
            .accessibilityLabel("显示缩放")
            .accessibilityValue(scale.label(shown))
            HStack {
                Text(scale.leading)
                Spacer()
                Text(scale.label(shown)).monospacedDigit().foregroundStyle(draft == nil ? Color.secondary : Color.accentColor)
                Spacer()
                Text(scale.trailing)
            }.font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct ScaleStrip: View {
    let modes: [DisplayMode]
    @Binding var selection: DisplayMode

    var body: some View {
        if let current = modes.firstIndex(of: selection), modes.count > 1 {
            let start = max(0, min(current - 2, modes.count - 5))
            let visible = modes.dropFirst(start).prefix(5)
            HStack(spacing: 12) {
                ForEach(visible) { mode in
                    let selected = selection == mode
                    let ratio = CGFloat(selection.width) / CGFloat(max(1, mode.width))
                    Button { selection = mode } label: {
                        VStack(spacing: 7) {
                            Text("Aa")
                                .font(.system(size: min(34, max(17, 24 * ratio)), weight: .medium, design: .serif))
                                .frame(maxWidth: .infinity, minHeight: 54)
                                .background(selected ? Color.accentColor.opacity(0.1) : .secondary.opacity(0.065),
                                            in: RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8)
                                    .stroke(selected ? Color.accentColor : .secondary.opacity(0.22), lineWidth: selected ? 2 : 1))
                            Text(mode.size).font(.caption).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                        }
                    }
                    .buttonStyle(.plain).help(mode.title)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }
}

struct ModeProtectionControls: View {
    @EnvironmentObject private var workspace: Workspace
    @ObservedObject var trial: ModeTrial
    let screen: DisplayInfo
    @State private var expanded = false

    init(screen: DisplayInfo, trial: ModeTrial) {
        self.screen = screen
        self.trial = trial
    }

    var body: some View {
        let saved = trial.preferences[screen.uuid]
        DisclosureGroup(isExpanded: $expanded) {
            Toggle(isOn: binding(\.resolution, current: screen.current)) {
                LabeledContent("分辨率", value: (saved.resolution ?? screen.current).title)
            }
            Toggle(isOn: binding(\.milliHz, current: screen.current.milliHz)) {
                LabeledContent("刷新率", value: saved.milliHz.map(DisplayMode.rateLabel) ?? screen.current.rate)
            }
            if saved.protectsMode, saved.updating(screen.current) != saved, saved.target(on: screen) == nil {
                Text("当前屏幕没有匹配的模式，已保持现状。").foregroundStyle(.orange)
            }
            Text("勾选时记住当前值。重连、唤醒或模式变化后试用恢复。15 秒内未确认会还原并停用该屏的分辨率与刷新率保护。按住 ⌥ 启动可停用模式、画面与布局保护。")
                .font(.caption).foregroundStyle(.secondary)
        } label: {
            LabeledContent("模式保护", value: trial.recoveringUUID == screen.uuid ? "正在试用" : saved.protectsMode ? "已开启" : "已关闭")
        }.disabled(trial.pending)
    }

    private func binding<Value>(_ path: WritableKeyPath<ModeProtection, Value?>, current: Value) -> Binding<Bool> {
        Binding(get: { trial.preferences[screen.uuid][keyPath: path] != nil }, set: { enabled in
            guard !trial.pending else { return }
            if enabled && (!ModeRecovery.canApply(screen, among: DisplayCatalog.screens(includeModes: false))
                || DisplayTrial.shared.busy || LayoutSession.shared.deadline != nil) {
                trial.error = "请先结束其他试用，并刷新屏幕。只支持已唤醒的独立桌面。"
                return
            }
            trial.objectWillChange.send()
            trial.preferences[screen.uuid][keyPath: path] = enabled ? current : nil
            workspace.modeRecovery.update()
        })
    }
}

struct TrialBanner: View {
    @ObservedObject var trial: ModeTrial
    var body: some View {
        if trial.pending {
            HStack {
                Text("\(trial.remaining) 秒后还原").monospacedDigit()
                Spacer()
                Button(trial.automatic ? "还原并停用" : "还原") { trial.revert() }.keyboardShortcut(.cancelAction)
                Button("保留") { trial.keep() }.buttonStyle(.borderedProminent)
            }.padding().background(.regularMaterial)
        } else if let error = trial.error {
            HStack {
                Text(error).foregroundStyle(.red)
                Spacer()
                Button("关闭") { trial.error = nil }
            }.padding()
        }
    }
}
