/**
 * [INPUT]: QuickCalculation 返回纯数字或用空格连接的数值与目标单位。搜索框和复制按钮共用复制反馈。
 * [OUTPUT]: CalculationCard 区分算式和换算，点击或回车时连同目标单位复制完整文本。
 * [POS]: 首页与启动器共用的原生视图。输入改变后重置提示，不读取剪贴板或保存历史。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct CalculationCard: View {
    let result: String
    @Binding var copied: Bool

    var body: some View {
        let measured = result.contains(" ")
        HStack(spacing: 14) {
            Image(systemName: measured ? "arrow.left.arrow.right" : "plus.forwardslash.minus").font(.title2)
                .foregroundStyle(.white).frame(width: 40, height: 40)
                .background(.indigo.gradient, in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 5) {
                Text(measured ? "单位换算" : "计算结果").font(.callout).foregroundStyle(.secondary)
                Text(verbatim: result).font(.system(.title2, design: .rounded).weight(.medium))
                    .monospacedDigit().textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button(copied ? "已复制" : "复制结果", systemImage: copied ? "checkmark" : "return") {
                copied = Self.copy(result)
            }
            .fixedSize().help("按回车复制结果")
        }
        .padding(16).toolSurface(radius: 18)
    }

    @MainActor static func copy(_ result: String) -> Bool {
        let board = NSPasteboard.general
        board.clearContents()
        return board.setString(result, forType: .string)
    }
}
