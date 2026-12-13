/**
 * [INPUT]: NSOpenPanel 返回单个本地文件。ImagePaletteReader 提供可点击的预览和按权重排列的主色。
 * [OUTPUT]: ImagePaletteSection 显示选图入口。ImagePaletteInspector 将预览、放大网格和主色的选择交给 PixelPanel。
 * [POS]: 整个页面拥有 ImagePaletteSession。离页、取消和替换清空旧图，迟到的结果不能恢复已关闭的预览。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import SwiftUI

@MainActor
final class ImagePaletteSession: ObservableObject {
    @Published private(set) var palette: ImagePalette?
    @Published private(set) var issue: String?
    @Published private(set) var loading = false
    @Published private(set) var panel: NSOpenPanel?
    private var task: Task<Void, Never>?

    func choose() {
        guard panel == nil, !loading else { return }
        let picker = NSOpenPanel()
        picker.title = "从图片取色"
        picker.prompt = "选择图片"
        picker.allowedContentTypes = PinnedImage.formats
        picker.allowsMultipleSelection = false
        picker.canChooseDirectories = false
        picker.resolvesAliases = false
        panel = picker
        picker.begin { [weak self, weak picker] result in
            guard let self, let picker, self.panel === picker else { return }
            self.panel = nil
            guard result == .OK, let url = picker.url else { return }
            self.load { try await ImagePaletteReader.shared.read(PinnedImage(url)) }
        }
    }

    func load(_ read: @escaping () async throws -> ImagePalette) {
        clear()
        loading = true
        task = Task { [weak self] in
            do {
                try Task.checkCancellation()
                let result = try await read()
                try Task.checkCancellation()
                self?.palette = result
            } catch {
                guard !Task.isCancelled else { return }
                self?.issue = error.localizedDescription
            }
            self?.loading = false
            self?.task = nil
        }
    }

    func clear() {
        let picker = panel
        panel = nil
        picker?.cancel(nil)
        task?.cancel()
        task = nil
        loading = false
        palette = nil
        issue = nil
    }
}

struct ImagePaletteSection: View {
    @ObservedObject var session: ImagePaletteSession
    let select: (PixelColor) -> Void

    var body: some View {
        Section {
            HStack {
                Label("图片取色", systemImage: "photo")
                Spacer()
                if session.loading {
                    ProgressView().controlSize(.small).accessibilityLabel("读取图片")
                    Button("取消") { session.clear() }
                } else {
                    if session.palette != nil {
                        Button("移除图片") { session.clear() }
                    }
                    Button(session.palette == nil ? "选择图片…" : "更换图片…") { session.choose() }
                        .disabled(session.panel != nil)
                }
            }
            if let issue = session.issue {
                Label(issue, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            if let palette = session.palette {
                ImagePaletteInspector(palette: palette, select: select)
                    .id(ObjectIdentifier(palette.image))
                    .padding(.vertical, 4)
            }
        } footer: {
            if session.palette != nil {
                Text("按首帧预览取色。大图会缩小至长边不超过 2048 像素，总计不超过 200 万像素。半透明像素取近似原色，不混入底色。")
            }
        }
    }
}

// MARK: - 点击图片时固定网格中心。只有用户明确选色时才更新最近颜色和对比度。
struct ImagePaletteInspector: View {
    let palette: ImagePalette
    let select: (PixelColor) -> Void
    @State private var point: ImagePalette.Point?
    @State private var locked = false

    private var focus: ImagePalette.Point { point ?? palette.center }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 16) {
                preview
                VStack(spacing: 5) {
                    magnifier
                    Text(verbatim: "x \(focus.x) · y \(focus.y)")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                    if let sample = palette.sample(focus) {
                        Button {
                            select(sample.color)
                        } label: {
                            HStack(spacing: 5) {
                                Circle().fill(sample.color.paint).frame(width: 12, height: 12)
                                    .overlay(Circle().strokeBorder(.primary.opacity(0.15)))
                                Text(sample.color.hex).monospaced()
                            }
                        }
                        .buttonStyle(.plain)
                        .help("选用 \(sample.color.hex)")
                        Text("不透明度 \(Int(sample.alpha))/255").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("全透明").foregroundStyle(.secondary)
                        Text("无法取色").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 136)
            }
            HStack {
                Text(verbatim: "\(palette.image.width) × \(palette.image.height) px")
                    .monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                if locked {
                    Button("恢复跟随指针") { locked = false }.buttonStyle(.link)
                } else {
                    Text("点击图片取色并固定网格。").foregroundStyle(.secondary)
                }
            }
            if !palette.suggestions.isEmpty {
                HStack(spacing: 8) {
                    Text("主色").foregroundStyle(.secondary)
                    ForEach(palette.suggestions, id: \.self) { color in
                        Button { select(color) } label: {
                            let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
                            shape.fill(color.paint).frame(maxWidth: .infinity, minHeight: 28, maxHeight: 28)
                                .overlay(shape.strokeBorder(.primary.opacity(0.15)))
                        }
                        .buttonStyle(.plain)
                        .help("选用 \(color.hex)")
                        .accessibilityLabel("选用主色 \(color.hex)")
                    }
                }
            }
        }
    }

    private func pick(_ pixel: ImagePalette.Point) {
        guard palette.contains(pixel) else { return }
        point = pixel
        locked = true
        if let sample = palette.sample(pixel) { select(sample.color) }
    }

    private var preview: some View {
        GeometryReader { proxy in
            let frame = palette.frame(in: proxy.size)
            let x = frame.minX + (CGFloat(focus.x) + 0.5) * frame.width / CGFloat(palette.image.width)
            let y = frame.minY + (CGFloat(focus.y) + 0.5) * frame.height / CGFloat(palette.image.height)
            ZStack {
                Image(decorative: palette.image, scale: 1)
                    .resizable().interpolation(.none)
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
                Circle().stroke(.black, lineWidth: 3)
                    .overlay(Circle().stroke(.white, lineWidth: 1.5))
                    .frame(width: 12, height: 12)
                    .position(x: x, y: y)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                guard !locked, case let .active(location) = phase,
                      let pixel = palette.point(at: location, in: frame), point != pixel else { return }
                point = pixel
            }
            .onTapGesture { location in
                if let pixel = palette.point(at: location, in: frame) { pick(pixel) }
            }
        }
        .frame(height: 204)
        .background(.primary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityLabel("图片预览。点击取色并固定放大网格")
    }

    // MARK: - 越过边界留空。透明像素显示棋盘，中心黑白双线在深浅底色上均可见。
    private var magnifier: some View {
        let count = 9, radius = count / 2
        let cell: CGFloat = 15
        let side = CGFloat(count) * cell
        let center = focus
        return Canvas { context, _ in
            for row in 0..<count {
                for column in 0..<count {
                    let p = ImagePalette.Point(x: center.x + column - radius, y: center.y + row - radius)
                    guard palette.contains(p) else { continue }
                    let box = CGRect(x: CGFloat(column) * cell, y: CGFloat(row) * cell, width: cell, height: cell)
                    let path = Path(box)
                    let opacity = (row + column).isMultiple(of: 2) ? 0.08 : 0.18
                    context.fill(path, with: .color(.primary.opacity(opacity)))
                    if let sample = palette.sample(p) {
                        context.fill(path, with: .color(sample.color.paint.opacity(Double(sample.alpha) / 255)))
                    }
                    context.stroke(path, with: .color(.primary.opacity(0.15)), lineWidth: 0.5)
                }
            }
            let box = Path(CGRect(x: CGFloat(radius) * cell, y: CGFloat(radius) * cell, width: cell, height: cell))
            context.stroke(box, with: .color(.black), lineWidth: 3)
            context.stroke(box, with: .color(.white), lineWidth: 1.5)
        }
        .frame(width: side, height: side)
        .contentShape(Rectangle())
        .onTapGesture { location in
            guard (0..<side).contains(location.x), (0..<side).contains(location.y) else { return }
            pick(.init(x: center.x + Int(location.x / cell) - radius, y: center.y + Int(location.y / cell) - radius))
        }
        .help("点击放大网格的任意像素取色")
        .accessibilityLabel("九乘九放大网格。点击选择像素")
    }
}
