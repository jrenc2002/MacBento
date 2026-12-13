/**
 * [INPUT]: Workspace 按屏幕身份提供完整模式和收藏。ScalingAudit 按需核对已安装尺寸。ModeTrial 负责试用及超时恢复。
 * [OUTPUT]: ModeBrowser 提供原生表格与收藏操作。ModeFilter 对桌面与渲染尺寸、放大率、已配置模式和收藏取交集。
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
    var aspect: String?
    var milliHz: Int?
    var favoritesOnly = false

    var configured: Set<DisplayMode>?

    func results(in modes: [DisplayMode], favorites: Set<String>, nativeWidth: Int? = nil) -> [DisplayMode] {
        let terms = query.lowercased()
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
            if let milliHz, milliHz != mode.milliHz { return false }
            if let aspect, aspect != Self.ratio(mode) { return false }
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

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let display = workspace.screens.first(where: { $0.uuid == displayUUID }) {
                let favorites = workspace.favorites[displayUUID] ?? []
                let visible = filter.results(in: display.modes, favorites: favorites,
                                             nativeWidth: display.scaleReference?.nativeWidth)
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
                filters(display.modes)
                    .onChange(of: display.modes) {
                        if filter.configured != nil { filter.configured = configuredModes(display) }
                    }
                modeTable(visible, display: display, favorites: favorites)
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
        .frame(minWidth: 620, idealWidth: 720, minHeight: 340, idealHeight: 500)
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

    // MARK: - 从完整列表取筛选值。刷新率按千分之一赫兹区分，零保留为自动。
    private func filters(_ modes: [DisplayMode]) -> some View {
        let ratios = Set(modes.map(ModeFilter.ratio)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let rates = Dictionary(grouping: modes, by: \.milliHz).compactMap { $0.value.first }
            .sorted { $0.milliHz < $1.milliHz }
        return HStack(spacing: 12) {
            Picker("像素密度", selection: $filter.density) {
                ForEach(ModeFilter.Density.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.labelsHidden().pickerStyle(.segmented).fixedSize()
            Picker("宽高比", selection: $filter.aspect) {
                Text("全部比例").tag(String?.none)
                ForEach(ratios, id: \.self) { Text($0).tag(Optional($0)) }
            }.labelsHidden()
            Picker("刷新率", selection: $filter.milliHz) {
                Text("全部刷新率").tag(Int?.none)
                ForEach(rates) { Text($0.rate).tag(Optional($0.milliHz)) }
            }.labelsHidden()
            Toggle("仅收藏", isOn: $filter.favoritesOnly).toggleStyle(.checkbox)
        }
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
