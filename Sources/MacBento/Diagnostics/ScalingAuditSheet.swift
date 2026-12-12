/**
 * [INPUT]: 观察 ScalingEditor 的已安装核验结果，按 ScalingAudit.Row 的请求和匹配状态筛选。
 * [OUTPUT]: ScalingAuditSheet 展示已安装的逻辑尺寸、两种密度的可用状态和未识别条目的位置。
 * [POS]: Diagnostics 的只读核对表。只筛选已验证的结果，不预览草稿或发出切换请求。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct ScalingAuditSheet: View {
    private enum Filter: CaseIterable {
        case all, high, standard, missing

        func matches(_ row: ScalingAudit.Row) -> Bool {
            switch self {
            case .all: true
            case .high: row.high == true
            case .standard: row.standard == true
            case .missing: row.high == false || row.standard == false
            }
        }
    }

    @ObservedObject var editor: ScalingEditor
    @Environment(\.dismiss) private var dismiss
    @State private var filter = Filter.all

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("已安装的缩放尺寸").font(.title2.bold())
            if let report = editor.audit {
                Text("按实际渲染像素核对。一个桌面尺寸可以分别请求 HiDPI 和标准模式。")
                    .foregroundStyle(.secondary)
                Picker("模式", selection: $filter) {
                    Text("全部尺寸").tag(Filter.all)
                    Text("HiDPI 可用").tag(Filter.high)
                    Text("标准可用").tag(Filter.standard)
                    Text("有缺失").tag(Filter.missing)
                }.pickerStyle(.segmented).labelsHidden()
                let rows = report.rows.filter(filter.matches)
                Table(rows) {
                    TableColumn("桌面尺寸") { Text($0.size.label).monospacedDigit() }
                    TableColumn("HiDPI · 2×") { status($0.high) }
                    TableColumn("标准 · 1×") { status($0.standard) }
                }
                .overlay {
                    if rows.isEmpty { Text("没有符合条件的尺寸").foregroundStyle(.secondary) }
                }
                if report.unknownCount > 0 {
                    let indices = report.unknownIndices.prefix(10).map { String($0) }.joined(separator: "、")
                    Text("未识别条目序号 " + indices + (report.unknownCount > 10 ? "…" : ""))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text("共 \(report.rows.count) 个尺寸 · HiDPI 可用 \(report.highCount) · 标准可用 \(report.standardCount) · 缺失 \(report.missingCount) 个模式")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                ContentUnavailableView("已安装的配置已变化", systemImage: "doc.badge.ellipsis",
                    description: Text("关闭窗口后请重新核对系统配置。"))
            }
            HStack {
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(22).frame(width: 560, height: 480)
    }

    @ViewBuilder private func status(_ value: Bool?) -> some View {
        if let value {
            if value { Label("已提供", systemImage: "checkmark.circle") }
            else { Label("缺失", systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
        } else {
            Text("未请求").foregroundStyle(.secondary)
        }
    }
}
