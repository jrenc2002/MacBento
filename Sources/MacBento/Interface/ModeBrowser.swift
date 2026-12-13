/**
 * [INPUT]: Workspace 按屏幕身份提供完整模式和收藏。ModeInspection 提供渲染位深和标志。ScalingAudit 按需核对已安装尺寸。ModeTrial 负责试用及超时恢复。
 * [OUTPUT]: ModeBrowser 提供原生表格与收藏操作。ModeFilter 合并多种宽高比、刷新率和位深，再与放大率、配置和收藏求交。
 * [POS]: 概览页的精确模式入口。筛选和选中行只改变本地状态，用户点试用后才请求切换。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct ModeFilter: Equatable {
    enum Density: String, CaseIterable {
        case all = "全部", high = "HiDPI", low = "LoDPI"
    }

    var query = ""
    var density = Density.all
    var aspects: Set<String> = []
    var rates: Set<Int> = []
    var depths: Set<Int> = []
    var favoritesOnly = false

    var configured: Set<DisplayMode>?

    func results(in modes: [DisplayMode], favorites: Set<String>, nativeWidth: Int? = nil,
                 inspections: [DisplayMode: ModeInspection] = [:]) -> [DisplayMode] {
        if self == ModeFilter() { return modes }
        let terms = query.isEmpty ? [] : query.lowercased()
            .replacingOccurrences(of: "％", with: "%")
            .replacingOccurrences(of: #"(?<=[0-9])\s*[x×*]\s*(?=[0-9])"#, with: "x", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace)
        let words = terms.filter { !$0.hasSuffix("%") }
        var magnification: (percent: Double, precision: Double)?
        for term in terms where term.hasSuffix("%") {
            let digits = term.dropLast().replacingOccurrences(of: ",", with: ".")
            guard magnification == nil, !digits.isEmpty, digits.allSatisfy({ $0.isNumber || $0 == "." }),
                  let value = Double(digits), value.isFinite, value > 0 else { return [] }
            let decimals = digits.firstIndex(of: ".").map { digits.distance(from: $0, to: digits.endIndex) - 1 } ?? 0
            guard decimals <= 1 else { return [] }
            magnification = (value, decimals == 0 ? 1 : 10)
        }
        return modes.filter { mode in
            if let configured, !configured.contains(mode) { return false }
            if let request = magnification {
                guard let nativeWidth, nativeWidth > 0, mode.width > 0 else { return false }
                let actual = Double(nativeWidth) * 100 / Double(mode.width)
                guard (actual * request.precision).rounded() == (request.percent * request.precision).rounded()
                else { return false }
            }
            if favoritesOnly && !favorites.contains(mode.id) { return false }
            if density != .all && (density == .high) != mode.hiDPI { return false }
            if !rates.isEmpty && !rates.contains(mode.milliHz) { return false }
            if !aspects.isEmpty && !aspects.contains(Self.ratio(mode)) { return false }
            if !depths.isEmpty {
                guard let depth = inspections[mode]?.depth, depths.contains(depth) else { return false }
            }
            guard !words.isEmpty else { return true }
            let dimensions = "\(mode.width)x\(mode.height) \(mode.pixelWidth)x\(mode.pixelHeight)"
            let rate = mode.rate.replacingOccurrences(of: " ", with: "").lowercased()
            let fields = [dimensions, rate, Self.ratio(mode), mode.hiDPI ? "hidpi" : "lodpi"]
            return words.allSatisfy { term in fields.contains { $0.contains(term) } }
        }
    }

    static func ratio(_ mode: DisplayMode) -> String {
        let w = mode.width, h = mode.height
        guard w > 0, h > 0 else { return "未知" }
        // 部分缩放模式会舍入一行或一列，例如 1366 × 768 和 1710 × 1068。
        let landscape = w >= h
        let long = Double(max(w, h)), short = Double(min(w, h))
        for (x, y) in [(16, 9), (16, 10), (4, 3), (3, 2), (21, 9), (32, 9)] {
            if abs(short - long * Double(y) / Double(x)) < 1 {
                return landscape ? "\(x):\(y)" : "\(y):\(x)"
            }
        }
        var a = w, b = h
        while b != 0 { (a, b) = (b, a % b) }
        return "\(w / a):\(h / a)"
    }
}

@MainActor
struct ModeBrowser: View {
    let displayUUID: String
    @ObservedObject var trial: ModeTrial
    @EnvironmentObject private var workspace: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var filter = ModeFilter()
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
                        guard let selected, !trial.pending, selected != display.current else { return }
                        trial.preview(selected, on: display)
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(selected == nil || selected == display.current || trial.pending)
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
        .overlay {
            if modes.isEmpty {
                ContentUnavailableView("没有符合条件的模式", systemImage: "line.3.horizontal.decrease.circle",
                                       description: Text(filter.configured?.isEmpty == true ? "没有匹配已安装缩放配置的模式。请取消“仅已配置”或核对配置。" : "试试其他尺寸，或重置筛选条件。"))
            }
        }
    }
}
