/**
 * [INPUT]: VirtualMatch 候选来自当前工作区。用户可以改填宽高比和期望长边，或单独选择关联。
 * [OUTPUT]: VirtualMatchControls 预览最简比例下最接近的整数桌面尺寸，点击后写入 VirtualDraft。
 * [POS]: 新建虚拟屏表单的可选入口。没有独立探测、连接和持久化。来源失效后不沿用旧尺寸。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct VirtualMatchControls: View {
    @Binding var draft: VirtualDraft
    let choices: [VirtualMatch]
    @State private var selected = ""
    @State private var link = false
    @State private var width = "16"
    @State private var height = "9"
    @State private var longEdge = "1920"

    private var source: VirtualMatch? { choices.first { $0.id == selected } }

    private var size: VirtualMatch.Size? {
        if !selected.isEmpty { return source?.mode(hiDPI: draft.profile.hiDPI) }
        guard let w = Int(width), let h = Int(height), let edge = Int(longEdge) else { return nil }
        return VirtualMatch.custom(width: w, height: h, longEdge: edge, hiDPI: draft.profile.hiDPI)
    }

    var body: some View {
        Picker("比例来源", selection: $selected) {
            Text("自定宽高比").tag("")
            ForEach(choices) { match in
                let duplicate = choices.contains { $0.uuid != match.uuid && $0.title == match.title }
                Text(match.title + (duplicate ? " · " + match.uuid.suffix(6) : "")).tag(match.id)
            }
            if !selected.isEmpty && source == nil { Text("屏幕已变更，请重选").tag(selected) }
        }
        .onChange(of: selected) { _, _ in link = false }
        if selected.isEmpty {
            LabeledContent("宽高比") {
                HStack {
                    TextField("比例宽度", text: $width).frame(width: 56)
                    Text("∶")
                    TextField("比例高度", text: $height).frame(width: 56)
                    Text("期望长边").padding(.leading, 8)
                    TextField("期望长边", text: $longEdge).frame(width: 66)
                }.labelsHidden().multilineTextAlignment(.trailing)
            }
        } else if let source {
            if draft.profile.link.members[source.uuid] != nil {
                Text("已关联这台屏幕。可在下方更改关联。").foregroundStyle(.secondary)
            } else {
                Toggle("套用时一起关联这台屏幕", isOn: $link)
            }
        }
        if let size {
            HStack {
                Label("\(String(size.width)) × \(String(size.height))", systemImage: "aspectratio")
                    .monospacedDigit()
                Spacer()
                Button(link ? "套用并关联" : "套用尺寸") {
                    draft.apply(size, associate: link ? source : nil)
                    link = false
                }
            }
            Text("按最接近的整数倍计算。套用只更新草稿，横竖方向变化时一并旋转其他模式。")
                .font(.callout).foregroundStyle(.secondary)
        } else {
            Text("请检查比例和长边。比例分量须在 1 至 16384 之间，桌面两边须在 200 至 \(String(draft.profile.hiDPI ? 8192 : 16384)) 之间。")
                .font(.callout).foregroundStyle(.secondary)
        }
    }
}
