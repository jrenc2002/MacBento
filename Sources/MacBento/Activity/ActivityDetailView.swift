/**
 * [INPUT]: ActivityProcessTable 交付同一进程在本帧的资源读数。ProcessDetail 按需补齐任务和亲属进程信息。
 * [OUTPUT]: ActivityDetailPage 仅在可见且未暂停时按帧读取。ActivityDetailView 展示读数并提供返回入口。
 * [POS]: 详情与排行共享采样节拍。离页、换帧或暂停时取消在途任务，暂停保留已读快照。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct ActivityDetailPage: View {
    let row: ProcessReading
    let frame: ActivityFrame
    let paused: Bool
    let back: () -> Void
    @State private var detail: ProcessDetail?
    @State private var loading = true

    var body: some View {
        ActivityDetailView(row: row, detail: detail, paused: paused, loading: loading, back: back)
            .task(id: paused ? nil : frame.sampledAt) {
                guard !paused else { return }
                let next = await ProcessDetail.sample(row, rows: frame.processes)
                guard !Task.isCancelled else { return }
                detail = next
                loading = false
            }
            .onDisappear { detail = nil }
    }
}

struct ActivityDetailView: View {
    let row: ProcessReading
    let detail: ProcessDetail?
    let paused: Bool
    let loading: Bool
    let back: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Button(action: back) {
                    Label("进程列表", systemImage: "chevron.left")
                        .padding(.horizontal, 12).padding(.vertical, 7).toolSurface(radius: 16)
                }
                .buttonStyle(.plain).keyboardShortcut(.cancelAction)
                Text(row.name).font(.headline).lineLimit(1).truncationMode(.middle).help(row.name)
                Spacer(minLength: 4)
                Text("PID \(String(row.id))").foregroundStyle(.secondary).monospacedDigit()
                if paused { Image(systemName: "pause.circle").accessibilityLabel("已暂停") }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 10) {
                        value("CPU", ActivityUnits.percent(row.cpu))
                        value("记账内存", ActivityUnits.bytes(row.footprint))
                        value("磁盘读出", ActivityUnits.rate(row.readPerSecond))
                        value("磁盘写入", ActivityUnits.rate(row.writtenPerSecond))
                    }
                    .padding(12)
                    .background(Color.accentColor.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))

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
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
    }

    private func relative(_ id: Int32, in detail: ProcessDetail) -> some View {
        HStack {
            Text(detail.names[id] ?? "名称未提供").lineLimit(1).truncationMode(.middle)
            Spacer()
            Text("PID \(String(id))").foregroundStyle(.secondary).monospacedDigit()
        }
        .padding(.horizontal, 12)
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
