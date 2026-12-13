/**
 * [INPUT]: 点击才接收 PinnedCaptures 的最近截图或用户选择的本地文件。AnnotationHistory 提供选区与下一序号，AnnotationFile 负责合成。
 * [OUTPUT]: AnnotationControls 打开单图编辑器。AnnotationWorkspace 支持拖动裁剪、绘制形状和点按标签。撤销和重做采用图标按钮。输入时将复制与撤销键留给文本框。
 * [POS]: 编辑器只持有一张预览。画布按原图坐标同步缩放底图和标注，选框只供预览。关闭取消待交付的复制。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI
import UniformTypeIdentifiers

struct AnnotationControls: View {
    let recent: PinnedImage?
    @ObservedObject var capture: CaptureController
    @State private var file: AnnotationFile?
    @State private var invalid = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Label("截图标注", systemImage: "pencil.tip.crop.circle")
                Spacer()
                Button("标注最近截图") {
                    if let recent { file = AnnotationFile(recent) }
                }.disabled(recent == nil)
                Button("选择图片…") { choose() }
            }
            .disabled(capture.action != nil)
            Text("裁剪图片，添加箭头、方框、实心遮盖、文字或序号。按保留区域的原始像素复制或另存 PNG。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .sheet(item: $file) { AnnotationEditor(file: $0) }
        .alert(PinError.file.rawValue, isPresented: $invalid) { Button("好") {} }
    }

    private func choose() {
        let picker = NSOpenPanel()
        picker.title = "选择要标注的图片"
        picker.prompt = "标注"
        picker.allowedContentTypes = PinnedImage.formats
        picker.resolvesAliases = false
        guard picker.runModal() == .OK, let url = picker.url, capture.action == nil else { return }
        guard let source = PinnedImage(screenshot: url) else { invalid = true; return }
        file = AnnotationFile(source)
    }
}

private struct AnnotationEditor: View {
    let file: AnnotationFile
    @Environment(\.dismiss) private var dismiss
    @State private var preview: PinnedImage.Preview?
    @State private var history = AnnotationHistory()
    @State private var task: Task<Void, Never>?
    @State private var notice: String?
    @State private var issue: String?
    @State private var typing = false

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Label("截图标注", systemImage: "pencil.tip.crop.circle").font(.headline)
                if let size = history.viewport?.size ?? preview?.pixels {
                    Text("\(String(Int(size.width))) × \(String(Int(size.height)))")
                        .monospacedDigit().foregroundStyle(.secondary)
                }
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if let preview {
                AnnotationWorkspace(preview: preview, history: $history) { typing = $0 }
                    .disabled(task != nil)
            } else {
                Spacer()
                if issue == nil { ProgressView("读取图片…") }
                Spacer()
            }
            HStack(spacing: 10) {
                if task != nil {
                    ProgressView().controlSize(.small)
                    Text("正在合成…")
                } else if let issue {
                    Label(issue, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                } else {
                    Text(notice ?? "拖动绘制形状，点按放置文字或序号。关闭后清空记录。")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                HStack {
                    Button("复制图片") { export(to: nil) }.keyboardShortcut(typing ? nil : KeyboardShortcut("c"))
                    Button("另存 PNG…") { save() }.buttonStyle(.borderedProminent).keyboardShortcut("s")
                }
                .disabled(history.marks.isEmpty || task != nil)
            }
        }
        .padding(18)
        .frame(width: 720, height: 528)
        .task {
            do {
                let value = try await file.preview()
                try Task.checkCancellation()
                preview = value
            } catch {
                if !Task.isCancelled { issue = error.localizedDescription }
            }
        }
        .onChange(of: history.marks.count) {
            notice = nil
            issue = nil
        }
        .onDisappear {
            task?.cancel()
            task = nil
            preview = nil
            history = AnnotationHistory()
        }
    }

    private func save() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "标注截图.png"
        panel.message = "请使用新文件名。已有图片不会被覆盖。"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        export(to: url)
    }

    private func export(to url: URL?) {
        guard task == nil, !history.marks.isEmpty else { return }
        issue = nil
        task = Task { [marks = history.marks] in
            defer { task = nil }
            do {
                if let url {
                    try await file.save(marks, to: url)
                    try Task.checkCancellation()
                    notice = "已另存为 \(url.lastPathComponent)。"
                } else {
                    let png = try await file.png(marks)
                    try Task.checkCancellation()
                    let board = NSPasteboard.general
                    board.clearContents()
                    if board.setData(png, forType: .png) { notice = "已复制标注图片。" }
                    else { issue = "无法复制图片。" }
                }
            } catch {
                if !Task.isCancelled { issue = error.localizedDescription }
            }
        }
    }
}

struct AnnotationWorkspace: View {
    let preview: PinnedImage.Preview
    @Binding var history: AnnotationHistory
    var editingChanged: (Bool) -> Void = { _ in }
    @FocusState private var typing: Bool
    @State var tool = AnnotationMark.Tool.arrow
    @State private var color = Color(.sRGB, red: 1, green: 0.22, blue: 0.16)
    @State private var caption = ""
    @State private var labelSize = AnnotationMark.LabelSize.regular
    @GestureState private var dragging: AnnotationMark?

    private var viewport: CGRect { history.viewport ?? CGRect(origin: .zero, size: preview.pixels) }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Picker("标注工具", selection: $tool) {
                    ForEach(AnnotationMark.Tool.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden().pickerStyle(.segmented).fixedSize()
                if tool != .crop {
                    ColorPicker("颜色", selection: $color, supportsOpacity: false)
                        .labelsHidden().help("标注颜色")
                }
                Spacer()
                Button("撤销", systemImage: "arrow.uturn.backward") { history.undo() }
                    .labelStyle(.iconOnly).help("撤销 ⌘Z")
                    .keyboardShortcut(typing ? nil : KeyboardShortcut("z")).disabled(history.marks.isEmpty)
                Button("重做", systemImage: "arrow.uturn.forward") { history.redo() }
                    .labelStyle(.iconOnly).help("重做 ⇧⌘Z")
                    .keyboardShortcut(typing ? nil : KeyboardShortcut("z", modifiers: [.command, .shift]))
                    .disabled(!history.canRedo)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .toolSurface(radius: 15)

            if tool == .crop {
                HStack {
                    Label("拖动框选保留区域，松手裁剪。可撤销。", systemImage: "crop")
                    Spacer()
                    let size = dragging?.result.size ?? viewport.size
                    Text("\(String(Int(size.width))) × \(String(Int(size.height))) 像素").monospacedDigit()
                }
                .foregroundStyle(.secondary).padding(.horizontal, 4)
            } else if tool.isLabel {
                HStack(spacing: 10) {
                    if tool == .text {
                        TextField("输入单行文字，再点按图片", text: $caption)
                            .focused($typing).onAppear { typing = true }
                        if !caption.isEmpty && AnnotationMark.validCaption(caption) == nil {
                            Label("请输入单行文字，最多 \(AnnotationMark.maxCharacters) 字", systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.orange).fixedSize()
                        } else {
                            Text("最多 \(AnnotationMark.maxCharacters) 字").foregroundStyle(.secondary)
                        }
                    } else {
                        Label("下一序号 \(history.nextStep)", systemImage: "number.circle")
                            .monospacedDigit()
                        Spacer()
                    }
                    Picker("字号", selection: $labelSize) {
                        ForEach(AnnotationMark.LabelSize.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented).fixedSize()
                }
                .padding(.horizontal, 4)
            }

            // 手势只挂在按比例缩放后的图片上，排除居中留白。预览和导出共用左上角原点。
            Color.clear
                .aspectRatio(viewport.size, contentMode: .fit)
                .overlay {
                    GeometryReader { proxy in
                        Canvas { graphics, size in
                            graphics.withCGContext { context in
                                history.drawPreview(preview, in: context, size: size, pending: dragging)
                            }
                        }
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: tool.isLabel ? 0 : 1)
                            .updating($dragging) { value, state, _ in state = mark(value, in: proxy.size) }
                            .onEnded { value in
                                if let stroke = mark(value, in: proxy.size) {
                                    history.append(stroke)
                                    typing = false
                                }
                            })
                    }
                }
                .clipped()
                .accessibilityLabel("标注预览，已编辑 \(history.marks.count) 次")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.quaternary.opacity(0.35))
        }
        .onChange(of: typing) { editingChanged(typing) }
    }

    private func mark(_ drag: DragGesture.Value, in size: CGSize) -> AnnotationMark? {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB),
              let ink = PixelColor(sRGBRed: rgb.redComponent, green: rgb.greenComponent, blue: rgb.blueComponent)
        else { return nil }
        return AnnotationMark(tool, color: ink, start: drag.startLocation, end: drag.location,
                              canvas: size, pixels: preview.pixels, viewport: viewport, caption: caption,
                              step: tool == .step ? history.nextStep : 1, labelSize: labelSize)
    }
}
