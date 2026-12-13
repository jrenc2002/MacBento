/**
 * [INPUT]: Workspace 按屏幕身份提供完整模式和收藏。ModeInspection 提供渲染位深和标志。ScalingAudit 按需核对已安装尺寸。ModeTrial 负责试用及超时恢复。
 * [OUTPUT]: ModeBrowser 提供原生表格、右键分配编号和独立于筛选的快速试用。ModeSelectors 和 ModeFilter 共用多选条件，ModeSummary 展示选中行。
 * [POS]: 概览页的精确模式入口。筛选和选中行只改变本地状态，用户点试用后才请求切换。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
struct ModeBrowser: View {
    let displayUUID: String
    @ObservedObject var trial: ModeTrial
    @EnvironmentObject private var workspace: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var filter = ModeFilter()
    @State private var showingPicks = false
    @State private var selectedID: DisplayMode.ID?
    @State private var inspections: [DisplayMode: ModeInspection] = [:]

    private struct Snapshot: Equatable {
        let id: CGDirectDisplayID
        let uuid: String
        let modes: [DisplayMode]
        let current: DisplayMode
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let display = workspace.screens.first(where: { $0.uuid == displayUUID }) {
                let unique = workspace.screens.filter { $0.uuid == displayUUID }.count == 1
                let favorites = workspace.favorites[displayUUID] ?? []
                let visible = filter.results(in: display.modes, favorites: favorites,
                                             nativeWidth: display.scaleReference?.nativeWidth, inspections: inspections)
                let selected = visible.first { $0.id == selectedID }
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("显示模式").font(.title2.weight(.semibold))
                        Text("\(display.name) · 当前 \(display.current.title) · \(display.current.rate)")
                            .foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Button { showingPicks = true } label: {
                        Label("收藏与系统模式", systemImage: "star.circle")
                    }
                    .disabled(!unique || trial.pending)
                    .popover(isPresented: $showingPicks) {
                        ModeQuickPicks(display: display, favorites: favorites) { mode in
                            showingPicks = false
                            preview(mode)
                        }
                        .disabled(!unique || trial.pending)
                    }
                    TextField("尺寸、刷新率或 125%", text: $filter.query)
                        .textFieldStyle(.roundedBorder).frame(width: 200)
                }
                ModeSelectors(modes: display.modes, inspections: inspections, filter: $filter)
                    .onChange(of: Snapshot(id: display.id, uuid: display.uuid, modes: display.modes,
                                           current: display.current), initial: true) {
                        inspections = ModeInspection.read(display)
                        if filter.configured != nil { filter.configured = configuredModes(display) }
                    }
                modeTable(visible, display: display, favorites: favorites)
                let focused = selected ?? display.current
                ModeSummary(mode: focused, current: focused == display.current, inspection: inspections[focused])
                HStack {
                    Text("\(visible.count) / \(display.modes.count) 个模式")
                        .monospacedDigit().foregroundStyle(.secondary)
                    Toggle("仅已配置", isOn: Binding(get: { filter.configured != nil }, set: {
                        filter.configured = $0 ? configuredModes(display) : nil
                    })).toggleStyle(.checkbox)
                        .help("只看本工具的已安装缩放配置与系统可用模式的交集。重新勾选可重读配置。")
                    Button("重置筛选") { filter = ModeFilter() }.disabled(filter == ModeFilter())
                    Spacer()
                    Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                    Button("试用 15 秒") {
                        if let selected { preview(selected) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!unique || selected == nil || selected == display.current || trial.pending)
                }
            } else {
                ContentUnavailableView("显示器已断开", systemImage: "display.trianglebadge.exclamationmark")
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(minWidth: 700, idealWidth: 800, minHeight: 396, idealHeight: 544)
    }

    // 仅在勾选后读取。身份、角度或文件无法核实时，空集合保持筛选有效。
    private func configuredModes(_ display: DisplayInfo) -> Set<DisplayMode> {
        guard let model = ScalingTarget.connectedModel(display) else { return [] }
        let angle = CGDisplayRotation(display.id)
        let rotated = angle == 90 || angle == 270
        guard [0, 90, 180, 270].contains(angle),
              let audit = ScalingAudit(model: model, state: ScalingInstallation(model: model).read(),
                                       modes: display.modes, rotated: rotated),
              CGDisplayRotation(display.id) == angle, DisplayCatalog.identity(display.id) == display.uuid
        else { return [] }
        return audit.matchingModes(in: display.modes, rotated: rotated)
    }

    private func preview(_ mode: DisplayMode) {
        let matches = workspace.screens.filter { $0.uuid == displayUUID }
        guard matches.count == 1, let display = matches.first,
              !trial.pending, mode != display.current, display.modes.contains(mode) else { return }
        trial.preview(mode, on: display)
        dismiss()
    }

    private func modeTable(_ modes: [DisplayMode], display: DisplayInfo, favorites: Set<String>) -> some View {
        Table(modes, selection: $selectedID) {
            TableColumn("桌面尺寸") { mode in
                HStack(spacing: 6) {
                    Image(systemName: "checkmark").opacity(mode == display.current ? 1 : 0)
                        .accessibilityHidden(mode != display.current).accessibilityLabel("当前模式")
                    Text(mode.size).monospacedDigit()
                }
            }.width(min: 120, ideal: 140)
            TableColumn("渲染尺寸") { mode in Text(mode.pixels).monospacedDigit() }
                .width(min: 102, ideal: 125)
            TableColumn("密度") { mode in Text(mode.hiDPI ? "HiDPI" : "LoDPI") }
                .width(min: 50, ideal: 65)
            TableColumn("宽高比") { mode in Text(ModeFilter.ratio(mode)).monospacedDigit() }
                .width(min: 65, ideal: 78)
            TableColumn("刷新率") { mode in Text(mode.rate).monospacedDigit() }
                .width(min: 88, ideal: 100)
            TableColumn("渲染位深") { mode in
                Text(inspections[mode]?.depth.map { "\($0) 位" } ?? "—")
                    .help("每个颜色通道的渲染位数。横线表示没有一致读数。")
            }.width(min: 67, ideal: 72)
            TableColumn("收藏") { mode in
                let saved = favorites.contains(mode.id)
                Button { workspace.toggleFavorite(display, mode: mode) } label: {
                    Image(systemName: saved ? "star.fill" : "star")
                        .foregroundStyle(saved ? Color.orange : Color.secondary)
                }
                .buttonStyle(.plain)
                .help(saved ? "取消收藏" : "收藏模式")
                .accessibilityLabel(saved ? "取消收藏该模式" : "收藏该模式")
            }.width(44)
        }
        .contextMenu(forSelectionType: DisplayMode.ID.self) { ids in
            if ids.count == 1, let id = ids.first, let mode = modes.first(where: { $0.id == id }),
               workspace.screens.filter({ $0.uuid == displayUUID }).count == 1 {
                ModeSlotMenu(display: display, mode: mode) { slot in
                    workspace.assignFavorite(mode, to: slot, on: display)
                }
            }
        }
        .overlay {
            if modes.isEmpty {
                ContentUnavailableView("没有符合条件的模式", systemImage: "line.3.horizontal.decrease.circle",
                                       description: Text(filter.configured?.isEmpty == true ? "没有匹配已安装缩放配置的模式。请取消“仅已配置”或核对配置。" : "试试其他尺寸，或重置筛选条件。"))
            }
        }
    }
}
