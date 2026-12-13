/**
 * [INPUT]: ModeBrowser 提供该屏的全部桌面档位、ModeInspection 渲染信息和当前筛选。
 * [OUTPUT]: ModeSelectors 用原生浮层多选，ModeSummary 展示当前或选中档位的状态。
 * [POS]: 模式浏览器的只读控件。仅改本页筛选，不访问设备，不触发显示试用。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct ModeSelectors: View {
    let modes: [DisplayMode]
    let inspections: [DisplayMode: ModeInspection]
    @Binding var filter: ModeFilter

    var body: some View {
        let aspects = Set(modes.map(ModeFilter.ratio)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let rates = Set(modes.map(\.milliHz)).sorted()
        let depths = Set(inspections.values.compactMap(\.depth)).sorted()
        HStack(spacing: 10) {
            Picker("像素密度", selection: $filter.density) {
                ForEach(ModeFilter.Density.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.labelsHidden().pickerStyle(.segmented).fixedSize()
            ModeChoices(title: "比例", items: aspects, selected: $filter.aspects) { $0 }
            ModeChoices(title: "刷新率", items: rates, selected: $filter.rates, label: DisplayMode.rateLabel)
            ModeChoices(title: "位深", items: depths, selected: $filter.depths) { "\($0) 位" }
                .disabled(depths.isEmpty && filter.depths.isEmpty)
                .help("按系统报告的每通道渲染位数筛选。位数未知时只在全部位深中显示。")
            Toggle("仅收藏", isOn: $filter.favoritesOnly).toggleStyle(.checkbox)
        }
    }
}

private struct ModeChoices<Value: Hashable>: View {
    let title: String
    let items: [Value]
    @Binding var selected: Set<Value>
    let label: (Value) -> String
    @State private var expanded = false

    var body: some View {
        let single = selected.count == 1 ? selected.first.map(label) : nil
        let name = single ?? (selected.isEmpty ? "全部\(title)" : "\(title) · \(selected.count)")
        Button {
            expanded = true
        } label: {
            HStack(spacing: 4) {
                Text(name).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .accessibilityLabel("\(title) · \(name)")
        .popover(isPresented: $expanded) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(title).font(.headline)
                    Spacer()
                    Button("全部") { selected.removeAll() }.disabled(selected.isEmpty)
                }
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 9) {
                        ForEach(items, id: \.self) { item in
                            Toggle(label(item), isOn: Binding(get: { selected.contains(item) }, set: { on in
                                if on { selected.insert(item) }
                                else { selected.remove(item) }
                            }))
                        }
                    }
                    .toggleStyle(.checkbox).frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 280).fixedSize(horizontal: false, vertical: true)
            }
            .padding(14).frame(width: 188)
        }
    }
}

struct ModeSummary: View {
    let mode: DisplayMode
    let current: Bool
    let inspection: ModeInspection?

    var body: some View {
        let labels = inspection?.labels ?? ["未取得系统标志"]
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Image(systemName: inspection?.hasWarning == true ? "exclamationmark.triangle" : "display")
                    .foregroundStyle(inspection?.hasWarning == true ? Color.orange : Color.accentColor)
                Text(current ? "当前模式" : "选中模式").fontWeight(.medium)
                Text(mode.title + " · " + mode.rate).monospacedDigit()
                Spacer()
                Text(labels.joined(separator: " · ")).font(.callout).foregroundStyle(.secondary)
            }
            Text("渲染 \(mode.pixels) · " + (inspection?.depth.map { "每通道 \($0) 位" } ?? "位深未知") +
                 "。系统报告的渲染格式不代表外接屏实际收到的信号。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
        .textSelection(.enabled)
    }
}
