/**
 * [INPUT]: WindowTiler 给出最近应用，WindowTile 提供布局，WindowAccess 只读授权状态。复用首页的玻璃控件。
 * [OUTPUT]: TilingPanel 预览每种布局，按用户选择分屏或还原。间距以逻辑点保存。
 * [POS]: 分屏的原生工具页。权限提示仅由授权按钮触发，预览和执行使用同一份分区算法。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
struct TilingPanel: View {
    @ObservedObject private var tiler = WindowTiler.shared
    @EnvironmentObject private var workspace: Workspace
    @AppStorage(WindowTiler.gapKey) private var gap = 0
    @State private var trusted = WindowAccess.trusted
    @State private var multiple = NSScreen.screens.count > 1

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    if let icon = tiler.target?.icon {
                        Image(nsImage: icon).resizable().frame(width: 40, height: 40)
                    } else {
                        Image(systemName: "macwindow").font(.title).foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tiler.target?.localizedName ?? "先切换到要分屏的应用")
                            .font(.headline).lineLimit(1)
                        Text("操作最近使用的应用窗口。可从菜单栏直接分屏。")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button("快捷键", systemImage: "command") { workspace.page = .shortcuts }
                        .buttonStyle(.plain).padding(.horizontal, 12).padding(.vertical, 7).toolSurface(radius: 17)
                }
                if !trusted {
                    HStack(spacing: 12) {
                        Image(systemName: "accessibility").foregroundStyle(.blue).font(.title2)
                        Text("移动其他应用的窗口需要辅助功能权限。").frame(maxWidth: .infinity, alignment: .leading)
                        Button("请求授权…") { WindowAccess.requestAccess() }.buttonStyle(.borderedProminent)
                    }
                    .padding(13).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 13))
                } else if let message = tiler.message {
                    Label(message, systemImage: tiler.failed ? "exclamationmark.triangle" : "checkmark.circle")
                        .foregroundStyle(tiler.failed ? Color.orange : Color.secondary)
                }
                ForEach(WindowTile.groups, id: \.title) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(group.title).font(.headline)
                        HStack(spacing: 10) {
                            ForEach(group.tiles, id: \.self) { tile in
                                Button { tiler.apply(tile) } label: { TilePreview(tile: tile) }
                                    .buttonStyle(.plain)
                                    .disabled(!trusted || (tile.crossesScreens && !multiple))
                                    .help(tile.crossesScreens && !multiple ? "需要第二块屏幕" : tile.title)
                            }
                        }
                    }
                }
                HStack {
                    Label("窗口间距", systemImage: "arrow.left.and.right")
                    Spacer()
                    Slider(value: Binding(get: { Double(gap) }, set: { gap = Int($0) }), in: 0...32, step: 1)
                        .accessibilityLabel("窗口间距").frame(maxWidth: 180)
                    Text("\(gap) 点").monospacedDigit().frame(minWidth: 44, alignment: .trailing)
                }
                Text("分屏避开菜单栏和程序坞。还原会回到连续分屏前的位置。全屏窗口需先退出全屏。")
                    .font(.callout).foregroundStyle(.secondary)
            }
            .padding(24)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            trusted = WindowAccess.trusted
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            multiple = NSScreen.screens.count > 1
        }
    }
}

private struct TilePreview: View {
    let tile: WindowTile
    @State private var hover = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        let area = CGRect(x: 0, y: 0, width: 52, height: 32)
        let example = CGRect(x: 0, y: 0, width: 30, height: 21)
        VStack(spacing: 7) {
            ZStack {
                if let box = tile.region(in: area, window: example, gap: 2) {
                    RoundedRectangle(cornerRadius: 5).fill(.tint.opacity(0.09))
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(.tint.opacity(0.52), lineWidth: 1))
                    RoundedRectangle(cornerRadius: 3).fill(Color.accentColor.gradient)
                        .frame(width: box.width, height: box.height).position(x: box.midX, y: box.midY)
                } else {
                    Image(systemName: tile == .tileRestore ? "arrow.uturn.backward" :
                            (tile == .tilePrevious ? "arrow.left.to.line" : "arrow.right.to.line"))
                        .font(.title2).foregroundStyle(Color.accentColor)
                }
            }
            .frame(width: area.width, height: area.height)
            Text(tile.title).lineLimit(1).font(.callout.weight(.medium))
        }
        .frame(maxWidth: .infinity).padding(.vertical, 11)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(hover && enabled ? Color.accentColor :
                    Color.primary.opacity(0.09), lineWidth: 1))
        .contentShape(Rectangle()).onHover { hover = $0 }
    }
}
