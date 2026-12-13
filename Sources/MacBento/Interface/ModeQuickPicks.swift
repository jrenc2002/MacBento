/**
 * [INPUT]: ModeSlots 按 UUID 提供五个编号。ScreenShortcut 从当前桌面匹配系统默认与原生模式。
 * [OUTPUT]: ModeQuickPicks 在筛选结果之外展示可试用的当前档位，缺席编号保留原始尺寸。ModeSlotMenu 给右键行分配编号。
 * [POS]: 模式浏览器的原生浮层。移除编号保留星标。仅显式试用向浏览器传回当前屏幕的完整模式。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct ModeQuickPicks: View {
    let display: DisplayInfo
    let favorites: Set<String>
    let preview: (DisplayMode) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("分辨率收藏", systemImage: "star").font(.headline)
            ForEach(ModeSlots.range, id: \.self) { slot in
                NumberedMode(slot: slot, display: display, favorites: favorites, preview: preview)
            }
            Divider()
            Label("系统模式", systemImage: "display").font(.headline)
            systemRow("默认", .defaultMode)
            systemRow("原生", .nativeMode)
            systemRow("半尺寸", .nativeHiDPI)
            Text("右键点按表格中的模式可指定编号。移除编号会保留星标。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(16).frame(width: 520)
    }

    private func systemRow(_ title: String, _ action: ShortcutAction) -> some View {
        ModePickRow(title: title, display: display, mode: ScreenShortcut.systemMode(action, on: display),
                    missing: "未找到匹配模式", preview: preview)
    }
}

private struct NumberedMode: View {
    let slot: Int
    let display: DisplayInfo
    let favorites: Set<String>
    let preview: (DisplayMode) -> Void
    @AppStorage private var saved: String?

    init(slot: Int, display: DisplayInfo, favorites: Set<String>, preview: @escaping (DisplayMode) -> Void) {
        self.slot = slot
        self.display = display
        self.favorites = favorites
        self.preview = preview
        _saved = AppStorage(ModeSlots(uuid: display.uuid).key(slot))
    }

    var body: some View {
        let mode = saved.flatMap { id in
            favorites.contains(id) ? display.modes.first { $0.id == id } : nil
        }
        HStack {
            ModePickRow(title: "收藏 \(slot)", display: display, mode: mode,
                        missing: saved.map(ModeSlots.unavailable) ?? "未指定", preview: preview)
            Button { saved = nil } label: { Image(systemName: "xmark.circle") }
                .buttonStyle(.borderless).disabled(saved == nil)
                .help("移除编号，保留星标").accessibilityLabel("移除收藏编号 \(slot)")
        }
    }
}

private struct ModePickRow: View {
    let title: String
    let display: DisplayInfo
    let mode: DisplayMode?
    let missing: String
    let preview: (DisplayMode) -> Void

    var body: some View {
        HStack {
            Text(title).frame(width: 56, alignment: .leading)
            if let mode {
                Text(ModeSlots.label(mode)).monospacedDigit()
                Spacer()
                if mode == display.current {
                    Label("当前", systemImage: "checkmark").foregroundStyle(.secondary)
                } else {
                    Button("试用 15 秒") { preview(mode) }.controlSize(.small)
                }
            } else {
                Text(missing).foregroundStyle(.secondary).monospacedDigit()
                Spacer()
            }
        }
        .frame(minHeight: 22)
    }
}

struct ModeSlotMenu: View {
    let display: DisplayInfo
    let mode: DisplayMode
    let assign: (Int) -> Void

    var body: some View {
        let slots = ModeSlots(uuid: display.uuid)
        ForEach(ModeSlots.range, id: \.self) { slot in
            let saved = slots[slot]
            if saved == mode.id {
                Button("移除收藏编号 \(slot)") { slots[slot] = nil }
            } else {
                Button(saved == nil ? "指定为收藏 \(slot)" : "替换收藏 \(slot)") { assign(slot) }
            }
        }
    }
}
