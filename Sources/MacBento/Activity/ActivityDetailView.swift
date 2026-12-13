/**
 * [INPUT]: ActivityProcessTable 提供当前帧和返回记录。ProcessDetail 核验亲属。ProcessTrend 从当前行提取趋势。
 * [OUTPUT]: ActivityDetailRequest 把亲属编号绑定到采样帧。ActivityDetailPage 按帧更新。ActivityDetailView 显示四项峰值和趋势，支持跳转与返回。
 * [POS]: 详情与排行共享采样节拍。换进程或换帧取消旧任务。暂停冻结趋势，离页释放详情与曲线。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct ActivityDetailRequest: Equatable {
    let process: ProcessIdentity
    let sampledAt: ContinuousClock.Instant

    init(_ row: ProcessReading, in frame: ActivityFrame) {
        process = ProcessIdentity(row)
        sampledAt = frame.sampledAt
    }

    // 名称来自 ProcessDetail 的启动时刻复核。同一编号在下一帧可能已指向另一个进程。
    func target(_ id: Int32, detail: ProcessDetail, in frame: ActivityFrame) -> ProcessIdentity? {
        guard sampledAt == frame.sampledAt, id > 0, id != process.pid, detail.names[id] != nil,
              let row = frame.processes.first(where: { $0.id == id }), row.started > 0 else { return nil }
        return ProcessIdentity(row)
    }
}

struct ActivityDetailPage: View {
    let row: ProcessReading
    let frame: ActivityFrame
    let paused: Bool
    @Binding var navigation: ActivityNavigation
    @State private var response: (request: ActivityDetailRequest, detail: ProcessDetail?)?
    @State private var trend = ProcessTrend()

    var body: some View {
        let request = ActivityDetailRequest(row, in: frame)
        let matches = response?.request == request
        let current = matches || (!paused && response?.request.process == request.process) ? response : nil
        ActivityDetailView(row: row, detail: current?.detail, paused: paused, loading: current == nil,
                           navigation: $navigation, follow: matches ? follow : nil, trend: trend)
            .onChange(of: request, initial: true) {
                trend.record(row, at: request.sampledAt, paused: paused)
            }
            .task(id: paused ? nil : request) {
                guard !paused else { return }
                let next = await ProcessDetail.sample(row, rows: frame.processes)
                guard !Task.isCancelled, navigation.selected == request.process else { return }
                response = (request, next)
            }
            .onDisappear {
                response = nil
                trend.clear()
            }
    }

    private func follow(_ id: Int32) {
        guard let response, let detail = response.detail, response.request.process == ProcessIdentity(row),
              navigation.selected == response.request.process,
              let destination = response.request.target(id, detail: detail, in: frame) else { return }
        navigation.visit(destination)
    }
}

struct ActivityDetailView: View {
    let row: ProcessReading
    let detail: ProcessDetail?
    let paused: Bool
    let loading: Bool
    @Binding var navigation: ActivityNavigation
    let follow: ((Int32) -> Void)?
    var trend = ProcessTrend()

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Button {
                    navigation.back()
                } label: {
                    Label(navigation.nested ? "返回" : "进程列表", systemImage: "chevron.left")
                        .padding(.horizontal, 12).padding(.vertical, 7).toolSurface(radius: 16)
                }
                .buttonStyle(.plain).keyboardShortcut(.cancelAction)
                if navigation.nested {
                    Button("进程列表", systemImage: "list.bullet") { navigation.showList() }
                        .labelStyle(.iconOnly).buttonStyle(.plain).help("返回进程列表")
                }
                Text(row.name).font(.headline).lineLimit(1).truncationMode(.middle).help(row.name)
                Spacer(minLength: 4)
                Text("PID \(String(row.id))").foregroundStyle(.secondary).monospacedDigit()
                if paused { Image(systemName: "pause.circle").accessibilityLabel("已暂停") }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 10) {
                        metric("CPU", .cpu, ActivityUnits.percent(row.cpu), tint: .blue)
                        metric("记账内存", .memory, ActivityUnits.bytes(row.footprint), tint: .purple)
                        metric("磁盘读出", .read, ActivityUnits.rate(row.readPerSecond), tint: .teal)
                        metric("磁盘写入", .write, ActivityUnits.rate(row.writtenPerSecond), tint: .orange)
                    }
                    .padding(12)
                    .background(Color.accentColor.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
                    .help("最近最多 \(ActivityFrame.trendLimit) 次采样。各项按自身峰值缩放。缺测处留空。")

                    if let detail {
                        HStack(spacing: 12) {
                            value("线程总数", detail.threads.map { String($0) } ?? "—")
                            value("运行中线程", detail.running.map { String($0) } ?? "—")
                            value("运行时长", Self.elapsed(detail.uptime))
                        }
                        .padding(.horizontal, 12)
                        Divider()
                        Label("父进程", systemImage: "arrow.turn.left.up").font(.headline)
                        if let pid = detail.parent { relative(pid, in: detail) }
                        else { Text("无法读取").foregroundStyle(.secondary) }
                        Divider()
                        Label("子进程", systemImage: "arrow.triangle.branch").font(.headline)
                        if let ids = detail.children {
                            if ids.isEmpty { Text("未发现子进程").foregroundStyle(.secondary) }
                            ForEach(ids, id: \.self) { relative($0, in: detail) }
                            if detail.truncated {
                                Text("仅列出前 \(ProcessDetail.childLimit) 个子进程。")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        } else { Text("无法读取").foregroundStyle(.secondary) }
                    } else if paused {
                        Text("继续采样后可查看线程和父子进程。").foregroundStyle(.secondary)
                    } else if loading {
                        ProgressView("读取进程详情…").controlSize(.small)
                    } else {
                        Text("当前无法读取线程或父子进程。").foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(row.id)
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
    }

    @ViewBuilder private func relative(_ id: Int32, in detail: ProcessDetail) -> some View {
        if let name = detail.names[id], id > 0 {
            Button { follow?(id) } label: {
                relativeLabel(name, id: id, linked: true)
            }
            .buttonStyle(.plain).disabled(follow == nil)
            .accessibilityHint("查看此进程的详情")
        } else {
            relativeLabel(detail.names[id] ?? "名称未提供", id: id, linked: false)
        }
    }

    private func relativeLabel(_ name: String, id: Int32, linked: Bool) -> some View {
        HStack {
            Text(name).lineLimit(1).truncationMode(.middle)
            Spacer()
            Text("PID \(String(id))").foregroundStyle(.secondary).monospacedDigit()
            if linked {
                Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(.tint)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 12)
        .contentShape(Rectangle())
    }

    private func metric(_ label: String, _ metric: ActivityFrame.Order, _ reading: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            value(label, reading)
            if trend.matches(row) {
                let peak = trend.peak(metric)
                ActivityPlot(values: trend.points, tint: tint) { point in
                    guard let peak, let value = point.value(metric) else { return nil }
                    return peak > 0 ? value / peak : 0
                }
                .frame(height: 36)
                Text("峰值 " + peakText(peak, metric))
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func peakText(_ peak: Double?, _ metric: ActivityFrame.Order) -> String {
        switch metric {
        case .cpu: ActivityUnits.percent(peak)
        case .memory: ActivityUnits.bytes(peak.flatMap { UInt64(exactly: $0) })
        case .read, .write: ActivityUnits.rate(peak)
        }
    }

    private func value(_ label: String, _ reading: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.callout).foregroundStyle(.secondary)
            Text(reading).fontWeight(.medium).monospacedDigit()
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    static func elapsed(_ seconds: UInt64?) -> String {
        guard let seconds else { return "—" }
        let days = seconds / 86_400
        let prefix = days == 0 ? "" : "\(days) 天 "
        let clock = [seconds / 3600 % 24, seconds / 60 % 60, seconds % 60]
        return prefix + clock.map { $0 < 10 ? "0\($0)" : String($0) }.joined(separator: ":")
    }
}
