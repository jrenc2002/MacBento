/**
 * [INPUT]: DisplayInfo 提供可用模式，Workspace 保存收藏并发起试用，ModeBrowser 浏览完整模式。
 * [OUTPUT]: ScaleControls 提供缩放、精确选择、筛选入口和收藏。Dimmer 提供分组软件调光。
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
    let screen: DisplayInfo

    var body: some View {
        let favorites = workspace.favorites[screen.uuid] ?? []
        let saved = screen.modes.filter { favorites.contains($0.id) }
        let choices = screen.choices
        let selection = Binding(get: { screen.current }, set: { workspace.trial.preview($0, on: screen) })
        let steps = screen.scaleSteps
        if steps.count > 1 {
            VStack(spacing: 8) {
                ScaleStrip(modes: steps, selection: selection)
                ScaleSlider(modes: steps, selection: selection)
                    .id(screen.current.id)
            }.padding(.vertical, 5)
        }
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
        if !saved.isEmpty {
            Menu {
                ForEach(saved) { mode in
                    Button(mode.title + " · " + mode.rate) { selection.wrappedValue = mode }
                }
            } label: { Label("收藏的模式", systemImage: "star") }
        }
    }
}

private struct ScaleSlider: View {
    let modes: [DisplayMode]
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
            .accessibilityLabel("显示缩放")
            .accessibilityValue(shown.title)
            HStack {
                Text("文字更大")
                Spacer()
                Text(shown.size).monospacedDigit().foregroundStyle(draft == nil ? Color.secondary : Color.accentColor)
                Spacer()
                Text("空间更多")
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

struct TrialBanner: View {
    @ObservedObject var trial: ModeTrial
    var body: some View {
        if trial.pending {
            HStack {
                Text("\(trial.remaining) 秒后还原").monospacedDigit()
                Spacer()
                Button("还原") { trial.revert() }.keyboardShortcut(.cancelAction)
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
