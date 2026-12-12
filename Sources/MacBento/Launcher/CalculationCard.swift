/**
 * [INPUT]: QuickCalculation 提供十进制结果。搜索框和复制按钮共用复制反馈。
 * [OUTPUT]: CalculationCard 显示结果，点击或回车时按纯文本写入剪贴板。
 * [POS]: 首页与启动器共用的原生视图。输入改变后重置提示，不读取剪贴板或保存历史。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct CalculationCard: View {
    let result: String
    @Binding var copied: Bool

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "plus.forwardslash.minus").font(.title2)
                .foregroundStyle(.white).frame(width: 40, height: 40)
                .background(.indigo.gradient, in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 5) {
                Text("计算结果").font(.callout).foregroundStyle(.secondary)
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
