/**
 * [INPUT]: 工作区显示器快照和 DisplayPattern 的名称、观察要点与绘图。
 * [OUTPUT]: DisplayPatternControls 展示九个可选小样。仅点击“全屏检测”才创建临时检测窗。
 * [POS]: 诊断页手动目测入口。选择图案只更新本页，离开后释放会话。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
struct DisplayPatternControls: View {
    let display: DisplayInfo
    @State private var pattern = DisplayPattern.grid
    @StateObject private var session = DisplayPatternSession()
    @Environment(\.displayScale) private var scale

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    ForEach(DisplayPattern.allCases, id: \.self) { item in
                        swatch(item)
                    }
                }
                HStack(spacing: 10) {
                    Text(pattern.hint).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button("全屏检测", systemImage: "arrow.up.left.and.arrow.down.right") {
                        session.show(pattern, on: display)
                    }
                    .fixedSize()
                }
                if let warning = session.warning {
                    Label(warning, systemImage: "info.circle").font(.callout).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
            .onDisappear { session.hide() }
        } header: {
            Text("屏幕检测")
        } footer: {
            Text("请目测坏点和色阶。全屏时按 ← 或 → 切换，按 Esc 或点按退出。")
        }
    }

    private func swatch(_ item: DisplayPattern) -> some View {
        let selected = item == pattern
        let border = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return Button {
            pattern = item
        } label: {
            VStack(spacing: 6) {
                Canvas { context, size in
                    context.withCGContext { item.draw(in: $0, bounds: CGRect(origin: .zero, size: size), scale: scale) }
                }
                .frame(height: 32)
                .clipShape(border)
                .overlay(border.strokeBorder(.primary.opacity(0.17), lineWidth: 1))
                .overlay(border.inset(by: -2).stroke(selected ? Color.accentColor : .clear, lineWidth: 2))
                Text(item.title).font(.caption).foregroundStyle(selected ? Color.accentColor : .secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(item.hint)
    }
}
