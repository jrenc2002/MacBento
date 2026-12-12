/**
 * [INPUT]: WindowVisibility 报告可见性。ActivitySession 在页面内提供资源读数和有限历史。
 * [OUTPUT]: ActivityPanel 显示整机概览、可搜索的进程排行与暂停开关，不提供结束进程操作。
 * [POS]: 活动监控的唯一入口。离开详情页即停止采样并丢弃读数。进程行按需绘制，不加载图标。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
struct ActivityPanel: View {
    @StateObject private var session = ActivitySession()
    @State private var order = ActivityFrame.Order.memory
    @State private var query = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Label("活动监控", systemImage: "waveform.path.ecg").font(.title2.bold())
                Spacer()
                Picker("刷新", selection: $session.interval) {
                    ForEach(ActivitySession.intervals, id: \.self) { Text("\($0) 秒").tag($0) }
                }
                .pickerStyle(.segmented).frame(maxWidth: 216)
                Button(session.paused ? "继续" : "暂停", systemImage: session.paused ? "play.fill" : "pause.fill") {
                    session.paused.toggle()
                }
                .buttonStyle(.plain).padding(.horizontal, 12).padding(.vertical, 7).toolSurface(radius: 16)
            }
            .padding(.horizontal, 20).padding(.vertical, 14)
            if let frame = session.frame {
                ActivitySummary(system: frame.system, cpu: session.cpuHistory, memory: session.memoryHistory)
                    .padding(.horizontal, 20)
                processList(frame)
            } else {
                Spacer()
                if session.paused { Text("已暂停采样").foregroundStyle(.secondary) }
                else { ProgressView("读取系统状态…") }
                Spacer()
            }
        }
        .background(WindowVisibility { session.setVisible($0) })
        .onDisappear { session.setVisible(false) }
    }

    private func processList(_ frame: ActivityFrame) -> some View {
        let rows = frame.ranked(by: order, query: query)
        return VStack(spacing: 10) {
            HStack(spacing: 12) {
                Text("进程").font(.headline)
                Text("\(rows.count)").monospacedDigit().foregroundStyle(.secondary)
                Spacer(minLength: 0)
                TextField("名称或编号", text: $query).textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 165).onExitCommand { query = "" }
                Picker("排序", selection: $order) {
                    ForEach(ActivityFrame.Order.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 135)
            }
            HStack(spacing: 12) {
                Text("名称").frame(maxWidth: .infinity, alignment: .leading)
                Text("编号").frame(width: 64, alignment: .trailing)
                Text("CPU").frame(width: 76, alignment: .trailing)
                Text("记账内存").frame(width: 100, alignment: .trailing)
            }.font(.callout).foregroundStyle(.secondary).padding(.horizontal, 10)
            Divider()
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { row in
                        HStack(spacing: 12) {
                            Text(row.name).lineLimit(1).truncationMode(.middle)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(String(row.id)).foregroundStyle(.secondary).frame(width: 64, alignment: .trailing)
                            Text(ActivityUnits.percent(row.cpu)).frame(width: 76, alignment: .trailing)
                            Text(ActivityUnits.bytes(row.footprint)).frame(width: 100, alignment: .trailing)
                        }.monospacedDigit().padding(.horizontal, 10).frame(height: 32)
                        Divider().opacity(0.5)
                    }
                    if rows.isEmpty {
                        Text(query.isEmpty ? "没有可读进程" : "没有匹配的进程")
                            .foregroundStyle(.secondary).padding()
                    }
                }
            }
            .id(order.rawValue + query)
            Text("进程 CPU 以一个核心为 100%。整机内存为估算值。首轮和缺失读数显示为横线。")
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
    }
}

private enum ActivityUnits {
    static func percent(_ value: Double?) -> String {
        guard let value else { return "—" }
        return value.formatted(.number.precision(.fractionLength(1))) + "%"
    }

    static func bytes(_ value: UInt64?) -> String {
        guard let value else { return "—" }
        return Int64(clamping: value).formatted(.byteCount(style: .memory))
    }

    static func rate(_ value: Double?) -> String {
        guard let value, value.isFinite, value >= 0, value < Double(Int64.max) else { return "—" }
        return Int64(value).formatted(.byteCount(style: .file)) + "/s"
    }
}

private struct ActivitySummary: View {
    let system: SystemReading
    let cpu: [Double]
    let memory: [Double]

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                metric("整机 CPU", symbol: "cpu", tint: .blue, value: ActivityUnits.percent(system.cpu),
                       detail: "全部核心", values: cpu)
                metric("内存用量", symbol: "memorychip", tint: .purple,
                       value: ActivityUnits.bytes(system.memoryUsed),
                       detail: "共 " + ActivityUnits.bytes(system.memoryTotal), values: memory)
            }
            HStack(spacing: 16) {
                detail("磁盘可用", "internaldrive", ActivityUnits.bytes(system.diskFree))
                    .help("启动数据卷总量 " + ActivityUnits.bytes(system.diskTotal))
                detail("交换空间", "arrow.left.arrow.right", ActivityUnits.bytes(system.swapUsed))
                detail("下载", "arrow.down.circle", ActivityUnits.rate(system.receivedPerSecond))
                detail("上传", "arrow.up.circle", ActivityUnits.rate(system.sentPerSecond))
            }
        }
    }

    private func detail(_ name: String, _ symbol: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(name, systemImage: symbol).font(.callout).foregroundStyle(.secondary)
            Text(value).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func metric(_ title: String, symbol: String, tint: Color, value: String,
                        detail: String, values: [Double]) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Label(title, systemImage: symbol).font(.callout.weight(.medium)).foregroundStyle(tint)
                Text(value).font(.system(.title, design: .rounded, weight: .semibold)).monospacedDigit()
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }.lineLimit(1).layoutPriority(1)
            Canvas { context, size in
                guard !values.isEmpty else { return }
                let plot = CGRect(origin: .zero, size: size).insetBy(dx: 4, dy: 4)
                guard !plot.isEmpty else { return }
                let step = plot.width / 29
                let origin = 30 - values.count
                var path = Path()
                for (i, ratio) in values.enumerated() {
                    let point = CGPoint(x: plot.minX + CGFloat(i + origin) * step, y: plot.minY + (1 - ratio) * plot.height)
                    if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
                if let point = path.currentPoint {
                    context.fill(Path(ellipseIn: CGRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6)),
                                 with: .color(tint))
                }
                context.stroke(path, with: .color(tint), lineWidth: 2)
            }.frame(height: 52).padding(.trailing, 3).accessibilityHidden(true)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.075), in: RoundedRectangle(cornerRadius: 16))
    }
}
