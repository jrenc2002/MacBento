/**
 * [INPUT]: SleepAssertions 提供按进程汇总的防休眠请求。用户点击查看或刷新时才读取一次。
 * [OUTPUT]: SleepAssertionControls 展示读取时间、进程编号、请求类型及数量。收起或离页时清空。
 * [POS]: Power 电池页的只读区域。与 MacBento 自身的 AwakeControls 开关和电池监听相互独立。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
struct SleepAssertionControls: View {
    @State private var expanded: Bool
    @State private var snapshot: SleepAssertions?
    @State private var job: Task<Void, Never>?

    init(snapshot: SleepAssertions? = nil) {
        _snapshot = State(initialValue: snapshot)
        _expanded = State(initialValue: snapshot != nil)
    }

    var body: some View {
        Section {
            HStack {
                Label("哪些应用在请求防休眠？", systemImage: "moon.zzz")
                Spacer()
                if job != nil {
                    ProgressView().controlSize(.small).accessibilityLabel("正在读取")
                } else {
                    Button(expanded ? "刷新" : "查看", action: refresh)
                }
                if expanded { Button("收起", action: close) }
            }
            if expanded, let snapshot {
                LabeledContent("共 \(snapshot.owners.count) 个进程") {
                    Text("读取于 \(snapshot.sampledAt.formatted(date: .omitted, time: .standard))")
                        .monospacedDigit()
                }
                .foregroundStyle(.secondary)
                ForEach(snapshot.owners) { owner in
                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 3) {
                            if let name = owner.name { Text(name).lineLimit(1).truncationMode(.middle) }
                            Text(verbatim: "PID \(owner.id)").monospacedDigit().foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 3) {
                            ForEach(SleepAssertions.Kind.allCases, id: \.self) { kind in
                                if let count = owner.counts[kind] {
                                    Text("\(kind.rawValue) × \(count)").monospacedDigit()
                                }
                            }
                        }
                        .layoutPriority(1)
                    }
                    .accessibilityElement(children: .combine)
                }
            } else if expanded && job == nil {
                Label("读取失败，请刷新重试。", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
        } footer: {
            if expanded {
                Text("保持亮屏也会阻止 Mac 空闲休眠。系统根据供电、网络和温度决定是否采纳请求。此列表不判断合盖或主动睡眠。")
            }
        }
        .onDisappear(perform: close)
    }

    // MARK: - 每次点击只发起一次查询。表单重绘或重建进程行不重复读取。
    private func refresh() {
        guard job == nil else { return }
        expanded = true
        job = Task {
            let result = await SleepAssertions.read()
            guard !Task.isCancelled else { return }
            snapshot = result
            job = nil
        }
    }

    private func close() {
        job?.cancel()
        job = nil
        expanded = false
        snapshot = nil
    }
}
