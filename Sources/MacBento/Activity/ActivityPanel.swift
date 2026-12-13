/**
 * [INPUT]: WindowVisibility 报告可见性。ActivitySession 提供快照和有限历史。ProcessIdentity 将详情锁定到同一进程。
 * [OUTPUT]: ActivityPanel 显示整机概览与暂停开关。ActivityProcessTable 按 CPU、内存或磁盘读写排序。点按进程进入详情，返回后保留筛选。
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
                ActivityProcessTable(frame: frame, order: $order, query: $query, paused: session.paused)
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
}

// MARK: - 排序、搜索与滚动仅使用当前快照。进程编号与名称共用一列，窄窗口也保留两项磁盘速率。
struct ActivityProcessTable: View {
    let frame: ActivityFrame
    @Binding var order: ActivityFrame.Order
    @Binding var query: String
    var paused = false
    @State private var selected: ProcessIdentity?

    var body: some View {
        if let selected {
            if let row = selected.resolve(in: frame.processes) {
                ActivityDetailPage(row: row, frame: frame, paused: paused) { self.selected = nil }
            } else {
                ContentUnavailableView {
                    Label("进程已退出或无法读取", systemImage: "questionmark.circle")
                } actions: {
                    Button("返回进程列表") { self.selected = nil }
                }
            }
        } else {
            listing
        }
    }

    private var listing: some View {
        let rows = frame.ranked(by: order, query: query)
        return VStack(spacing: 10) {
            HStack(spacing: 8) {
                Text("进程").font(.headline)
                Text("\(rows.count)").monospacedDigit().foregroundStyle(.secondary)
                Spacer(minLength: 0)
                TextField("名称或编号", text: $query).textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 165).onExitCommand { query = "" }
                Picker("排序", selection: $order) {
                    ForEach(ActivityFrame.Order.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 214)
            }
            ProcessLine(row: nil).foregroundStyle(.secondary)
            Divider()
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { row in
                        Button {
                            selected = ProcessIdentity(row)
                        } label: {
                            ProcessLine(row: row).frame(height: 42).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("查看线程、运行时长和父子进程")
                        .overlay(alignment: .bottom) { Divider().opacity(0.5) }
                    }
                    if rows.isEmpty {
                        Text(query.isEmpty ? "没有可读进程" : "没有匹配的进程")
                            .foregroundStyle(.secondary).padding()
                    }
                }
            }
            .id(order.rawValue + query)
            Text("点击进程查看详情。进程 CPU 以一个核心为 100%。整机内存为估算值。首轮速率和缺测显示为横线。\n磁盘读写按内核记入各进程的字节数计算，未按磁盘卷拆分。")
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
    }
}

private struct ProcessLine: View {
    let row: ProcessReading?

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                if let row {
                    Text(row.name).font(.body).truncationMode(.middle).help(row.name)
                    HStack(spacing: 4) {
                        Text("PID \(String(row.id))")
                        Image(systemName: "chevron.right").imageScale(.small).accessibilityHidden(true)
                    }
                    .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("名称与编号")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(row == nil ? "CPU" : ActivityUnits.percent(row?.cpu))
                .frame(width: 62, alignment: .trailing)
            Text(row == nil ? "记账内存" : ActivityUnits.bytes(row?.footprint))
                .frame(width: 84, alignment: .trailing)
            Text(row == nil ? "磁盘读出" : ActivityUnits.rate(row?.readPerSecond))
                .frame(width: 86, alignment: .trailing)
            Text(row == nil ? "磁盘写入" : ActivityUnits.rate(row?.writtenPerSecond))
                .frame(width: 86, alignment: .trailing)
        }
        .lineLimit(1).minimumScaleFactor(0.82).monospacedDigit().font(.callout).padding(.horizontal, 10)
    }
}

enum ActivityUnits {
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
        if value == 0 { return "0 B/s" }
        if value < 1 { return "<1 B/s" }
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
