/**
 * [INPUT]: AdvancedPanel 提供当页显示器。XDRTrial 负责限时切换、复核和还原。
 * [OUTPUT]: XDRSection 提供倍率选择、风险确认、倒计时、停止和结果提示。
 * [POS]: 与 EDRProbe 分开显示。进入页面不读取色表，不激活亮点，不自动试用。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
struct XDRSection: View {
    let display: DisplayInfo
    @StateObject private var trial = XDRTrial()
    @State private var percent = 115.0
    @State private var confirming = false
    private var factor: String { String(format: "%.2f ×", percent / 100) }

    var body: some View {
        Section {
            HStack(spacing: 12) {
                Text("色表增益")
                Slider(value: $percent, in: 105...150, step: 5)
                    .accessibilityLabel("色表增益")
                    .accessibilityValue(factor)
                    .disabled(trial.seconds > 0)
                Text(factor).monospacedDigit()
            }
            LabeledContent {
                if trial.seconds > 0 {
                    Button("立即还原") { trial.stop() }
                } else {
                    Button("试用 15 秒…") { confirming = true }
                }
            } label: {
                if trial.seconds > 0 {
                    Text("剩余 \(trial.seconds) 秒").monospacedDigit()
                } else {
                    Text("内建 XDR 屏")
                    Text("仅使用原厂配置和默认调色。")
                }
            }
            if let status = trial.status {
                Text(status)
                    .foregroundStyle(trial.failed ? Color.orange : Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } header: {
            Text("XDR 亮度试用 · 实验功能")
        } footer: {
            Text("试用时在屏角显示亮点，并对整屏色表应用增益。倍数不代表实际亮度。切换应用或离开本页会结束试用。")
                .fixedSize(horizontal: false, vertical: true)
        }
        .background(WindowVisibility { visible in
            if !visible { trial.stop() }
        })
        .onChange(of: EDRProbeTarget(display)) {
            confirming = false
            trial.stop()
        }
        .onDisappear { trial.stop() }
        .alert("试用 \(factor) 色表增益？", isPresented: $confirming) {
            Button("取消", role: .cancel) {}
            Button("开始试用") { trial.start(display, gain: percent / 100) }
        } message: {
            Text("会临时修改「\(display.name)」的整屏色表。超出系统公开范围，存在偏色、过亮、黑屏和高光细节丢失风险。请先退出其他调色工具。试用最多 15 秒，结束时尝试恢复原色表。")
        }
    }
}
