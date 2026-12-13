/**
 * [INPUT]: AdvancedPanel 给出外接屏、检测轮次和异步时序。SignalTarget 读取独立直连屏的当前格式与候选交集。
 * [OUTPUT]: SignalSection 展示实际选中项和限制原因。选择后明确确认才发起 SignalTrial。
 * [POS]: 高级显示页只在检测时读取。屏幕变化会废弃旧选择。倒计时和还原由独立确认窗负责。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
struct SignalSection: View {
    let display: DisplayInfo
    let signal: DisplaySignal?
    let revision: Int
    @State private var target: SignalTarget?
    @State private var issue: String?
    @State private var pending: SignalMode?

    private struct Reading: Equatable {
        let id: CGDirectDisplayID
        let revision: Int
        let loaded: Int?
    }

    var body: some View {
        Group {
            if let target {
                SignalOptions(current: target.link.active, options: target.options, reason: target.reason) {
                    pending = $0
                }
            } else {
                Section("传输色彩") { Text(issue ?? "正在核实时序和可用格式…").foregroundStyle(.secondary) }
            }
        }
        .onChange(of: Reading(id: display.id, revision: revision, loaded: signal?.revision), initial: true) {
            pending = nil
            target = nil
            issue = nil
            guard !DisplayTrial.shared.busy else { return }
            do { target = try SignalTarget(display, signal: signal, revision: revision) }
            catch { issue = error.localizedDescription }
        }
        .alert("试用新的传输色彩？", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        ), presenting: pending) { mode in
            Button("试用 \(DisplayPreview.timeout) 秒", role: .destructive) {
                if let target { SignalTrial.begin(mode, on: target) }
            }
            Button("取消", role: .cancel) {}
        } message: { mode in
            Text("「\(display.name)」将尝试 \(mode.title)。画面会短暂中断，设备不兼容时会黑屏。未确认时尝试恢复原格式。")
        }
    }
}

struct SignalOptions: View {
    let current: SignalMode
    let options: [SignalMode]
    let reason: String?
    let select: (SignalMode) -> Void

    var body: some View {
        Section {
            LabeledContent("当前格式", value: current.title)
            if let reason {
                Text(reason).foregroundStyle(.secondary)
            } else {
                Menu("试用其他格式…") {
                    ForEach(options, id: \.self) { mode in
                        Button(mode.title) { select(mode) }
                    }
                }
            }
        } header: {
            Label("传输色彩", systemImage: "cable.connector")
        } footer: {
            if !options.isEmpty {
                Text("仅列出当前传输曲线下可核实的格式。试用后请在 \(DisplayPreview.timeout) 秒内确认。保留仅在本次运行中生效。")
            }
        }
    }
}
