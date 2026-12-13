/**
 * [INPUT]: QuickCalculation 区分算式、单位和时间。父视图传入回车复制状态，卡片仅记录其他行的点击反馈。
 * [OUTPUT]: CalculationCard 显示默认复制项。时间换算提供四行独立复制，算式和单位保留单行。
 * [POS]: 首页与启动器共用的原生视图。输入改变后重置提示，不读取剪贴板或保存历史。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct CalculationCard: View {
    let result: CalculationResult
    @Binding var copied: Bool
    @State private var alternate: TimeConversion.Field?

    var body: some View {
        HStack(spacing: 14) {
            switch result {
            case .number(let value):
                single(value, title: "计算结果", symbol: "plus.forwardslash.minus")
            case .unit(let value):
                single(value, title: "单位换算", symbol: "arrow.left.arrow.right")
            case .time(let time):
                icon("clock.arrow.2.circlepath")
                timeRows(time)
            }
        }
        .padding(16).toolSurface(radius: 18)
        .onChange(of: result) { alternate = nil }
        .onChange(of: copied) { if copied { alternate = nil } }
    }

    private func icon(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.title2)
            .foregroundStyle(.white).frame(width: 40, height: 40)
            .background(.indigo.gradient, in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder private func single(_ value: String, title: String, symbol: String) -> some View {
        icon(symbol)
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.callout).foregroundStyle(.secondary)
            Text(verbatim: value).font(.system(.title2, design: .rounded).weight(.medium))
                .monospacedDigit().textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 0)
        Button(copied ? "已复制" : "复制结果", systemImage: copied ? "checkmark" : "return") {
            copied = Self.copy(result)
        }
        .fixedSize().help("按回车复制结果")
    }

    private func timeRows(_ time: TimeConversion) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
            ForEach(TimeConversion.Field.allCases, id: \.self) { field in
                let primary = field == time.primary
                let done = primary ? copied : alternate == field
                GridRow {
                    Text(field.rawValue).font(.callout).foregroundStyle(.secondary).fixedSize()
                    Text(verbatim: time[field]).monospacedDigit().fontWeight(primary ? .semibold : .regular)
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    Button(done ? "已复制" : "复制", systemImage: done ? "checkmark" : (primary ? "return" : "doc.on.doc")) {
                        let success = Self.write(time[field])
                        copied = primary && success
                        alternate = !primary && success ? field : nil
                    }
                    .controlSize(.small).fixedSize()
                    .accessibilityLabel("复制" + field.rawValue)
                    .help((primary ? "按回车或点击复制" : "点击复制") + field.rawValue)
                }
            }
        }
    }

    @MainActor static func copy(_ result: CalculationResult) -> Bool { write(result.value) }

    @MainActor private static func write(_ value: String) -> Bool {
        let board = NSPasteboard.general
        board.clearContents()
        return board.setString(value, forType: .string)
    }
}
