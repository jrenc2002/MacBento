/**
 * [INPUT]: LayoutDraft 提供非镜像桌面。LayoutGuide 检查贴边落点，LayoutProjection 把预览换算到同一比例。
 * [OUTPUT]: LayoutAlignmentControls 预览十二种参照屏对齐。LayoutPreview 为对齐与已存方案共用主屏和编号缩略图。
 * [POS]: 排列页的精确对齐入口。预览不改变草稿，点按后只写草稿，不访问系统设备。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

enum LayoutSide: String, CaseIterable {
    case left = "左侧", right = "右侧", above = "上方", below = "下方"

    var horizontal: Bool { self == .left || self == .right }
}

enum LayoutAnchor: CaseIterable {
    case start, center, end

    func title(on side: LayoutSide) -> String {
        switch self {
        case .start: return side.horizontal ? "顶部" : "左边"
        case .center: return "居中"
        case .end: return side.horizontal ? "底部" : "右边"
        }
    }

    func offset(_ difference: CGFloat) -> CGFloat {
        switch self {
        case .start: return 0
        case .center: return (difference / 2).rounded()
        case .end: return difference
        }
    }
}

extension LayoutDraft {
    func aligned(_ id: CGDirectDisplayID, nextTo reference: CGDirectDisplayID,
                 side: LayoutSide, anchor: LayoutAnchor) -> LayoutDraft? {
        guard isValid, id != reference,
              let moving = desktops.first(where: { $0.id == id })?.frame,
              let fixed = desktops.first(where: { $0.id == reference })?.frame else { return nil }
        let origin: CGPoint
        if side.horizontal {
            origin = CGPoint(x: side == .left ? fixed.minX - moving.width : fixed.maxX,
                             y: fixed.minY + anchor.offset(fixed.height - moving.height))
        } else {
            origin = CGPoint(x: fixed.minX + anchor.offset(fixed.width - moving.width),
                             y: side == .above ? fixed.minY - moving.height : fixed.maxY)
        }
        // 拖动允许就近寻找空位，精确对齐只能使用用户指定的位置。
        guard let placement = placement(id, to: origin, tolerance: 0), placement.frame.origin == origin,
              let index = screens.firstIndex(where: { $0.id == id }) else { return nil }
        var result = self
        result.screens[index].frame.origin = origin
        if id == main { result.makeMain(main) }
        return result.isValid ? result : nil
    }
}

// ---- 预览跟随当前草稿编号，主屏白条与排列画布一致。 ----
struct LayoutPreview: View {
    let draft: LayoutDraft
    var highlighted: CGDirectDisplayID?

    var body: some View {
        GeometryReader { proxy in
            let screens = draft.desktops
            let map = LayoutProjection(desktops: screens, size: proxy.size)
            ForEach(screens) { screen in
                let frame = map.canvas(screen.frame)
                RoundedRectangle(cornerRadius: 4)
                    .fill((highlighted == nil || highlighted == screen.id ? Color.accentColor : .secondary).gradient)
                    .frame(width: max(1, frame.width - 2), height: max(1, frame.height - 2))
                    .overlay(alignment: .top) {
                        if screen.id == draft.main && frame.height >= 8 {
                            Capsule().fill(.white).frame(height: 2).padding(3)
                        }
                    }
                    .overlay {
                        if frame.width > 24 && frame.height > 21 {
                            Text("\(draft.number(screen))").font(.caption.bold()).foregroundStyle(.white)
                        }
                    }
                    .position(x: frame.midX, y: frame.midY)
            }
        }
        .clipped()
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 9))
        .accessibilityHidden(true)
    }
}

struct LayoutAlignmentControls: View {
    @Binding var draft: LayoutDraft
    @State private var subject: CGDirectDisplayID?
    @State private var reference: CGDirectDisplayID?
    @State private var side: LayoutSide = .right
    @State private var anchor: LayoutAnchor = .center

    var body: some View {
        let screens = draft.desktops
        if let moving = screens.first(where: { $0.id == subject }) ?? screens.first(where: { $0.id != draft.main }) {
            let peers = screens.filter { $0.id != moving.id }
            if let fixed = peers.first(where: { $0.id == reference }) ??
                peers.first(where: { $0.id == draft.main }) ?? peers.first {
                editor(moving, fixed, peers: peers)
            }
        }
    }

    private func editor(_ moving: LayoutScreen, _ fixed: LayoutScreen, peers: [LayoutScreen]) -> some View {
        let current = draft
        let result = current.aligned(moving.id, nextTo: fixed.id, side: side, anchor: anchor)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                LayoutPreview(draft: result ?? draft, highlighted: moving.id)
                    .frame(width: 140, height: 92)
                VStack {
                    Picker("移动屏幕", selection: Binding(get: { moving.id }, set: {
                        subject = $0
                        if fixed.id == $0 { reference = moving.id }
                    })) {
                        ForEach(draft.desktops) { screen in
                            Text("\(draft.number(screen)) · \(screen.name)").tag(screen.id)
                        }
                    }
                    Picker("参照屏幕", selection: Binding(get: { fixed.id }, set: { reference = $0 })) {
                        ForEach(peers) { screen in
                            Text("\(draft.number(screen)) · \(screen.name)").tag(screen.id)
                        }
                    }
                    .disabled(peers.count == 1)
                }
            }
            Picker("相对位置", selection: $side) {
                ForEach(LayoutSide.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            Picker("边缘对齐", selection: $anchor) {
                ForEach(LayoutAnchor.allCases, id: \.self) { Text($0.title(on: side)).tag($0) }
            }
            .pickerStyle(.segmented)
            HStack {
                Text(result == nil ? "该位置不可用，请换一个位置。" :
                        result == draft ? "草稿已对齐。" : "先更新草稿，点“试用布局”才会切换。")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("更新草稿") {
                    if let result, draft == current { draft = result }
                }
                .disabled(result == nil || result == draft)
            }
        }
    }
}
