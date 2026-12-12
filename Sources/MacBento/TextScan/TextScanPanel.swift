/**
 * [INPUT]: 文件选择器、显式粘贴操作和 TextScanner 的中英文识别结果。
 * [OUTPUT]: TextScanPanel 显示可编辑的文字。复制、清空和取消均由用户触发。
 * [POS]: TextScan 的交互边界。离开页面时取消请求并清空，失败时保留上次文字。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct TextScanPanel: View {
    @State private var scanner = TextScanner()
    @State private var task: Task<Void, Never>?
    @State private var choosing = false
    @State private var hasResult = false
    @State private var text = ""
    @State private var error: String?
    @State private var copied = false

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 10) {
                Image(systemName: "text.viewfinder").font(.title).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 3) {
                    Text("图片转文字").font(.headline)
                    Text("中文与英文 · 本机识别").foregroundStyle(.secondary)
                }
                Spacer()
                if task == nil {
                    sourceButtons
                } else {
                    ProgressView().controlSize(.small)
                    Text("正在识别…").foregroundStyle(.secondary)
                    Button("取消") { cancel() }
                }
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange).frame(maxWidth: .infinity, alignment: .leading)
            }
            VStack(spacing: 0) {
                HStack {
                    Text("识别结果").font(.headline)
                    Text("\(text.count) 字符").monospacedDigit().foregroundStyle(.secondary)
                    Spacer()
                    Button("清空") { clear() }.disabled(!hasResult || task != nil)
                    Button(copied ? "已复制" : "复制全文", systemImage: copied ? "checkmark" : "doc.on.doc") {
                        copyText()
                    }.disabled(text.isEmpty || task != nil)
                }
                .padding(14)
                Divider()
                if !hasResult && task == nil {
                    ContentUnavailableView("选择图片或粘贴截图", systemImage: "photo.on.rectangle",
                                           description: Text("识别后可以在这里修改文字。"))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    TextEditor(text: $text)
                        .accessibilityLabel("编辑识别结果")
                        .font(.body).lineSpacing(5)
                        .scrollContentBackground(.hidden)
                        .disabled(task != nil).padding(10)
                }
            }
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.1)))
            Label("只读取所选图片的第一帧。离开页面后清空文字。", systemImage: "lock")
                .font(.callout).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(22)
        .background(Color(nsColor: .windowBackgroundColor))
        .onChange(of: text) { copied = false }
        .onDisappear { clear() }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.image]) { result in
            switch result {
            case .success(let url): start(.file(url))
            case .failure(let failure):
                if (failure as? CocoaError)?.code != .userCancelled { error = TextScanError.invalidImage.rawValue }
            }
        }
    }

    @ViewBuilder private var sourceButtons: some View {
        let paste = Button("粘贴图片", systemImage: "doc.on.clipboard") { pasteImage() }
        let choose = Button("选择图片…", systemImage: "photo") { choosing = true }
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    paste.buttonStyle(.glass)
                    choose.buttonStyle(.glassProminent)
                }
            }
        } else {
            paste
            choose.buttonStyle(.borderedProminent)
        }
        #else
        paste
        choose.buttonStyle(.borderedProminent)
        #endif
    }

    // MARK: - 只接受图片字节。剪贴板中的地址不会触发文件读取或网络请求。
    private func pasteImage() {
        let board = NSPasteboard.general
        let formats: [NSPasteboard.PasteboardType] = [.png, .init(UTType.jpeg.identifier),
                                                       .init(UTType.heic.identifier), .tiff]
        guard let type = board.availableType(from: formats), let data = board.data(forType: type) else {
            error = "剪贴板中没有可用的图片。文件请用“选择图片”打开。"
            return
        }
        start(.bytes(data))
    }

    private func copyText() {
        let board = NSPasteboard.general
        board.clearContents()
        copied = board.setString(text, forType: .string)
        error = copied ? nil : "无法写入剪贴板。"
    }

    private func start(_ source: TextScanSource) {
        cancel()
        copied = false
        error = nil
        task = Task {
            do {
                let result = try await scanner.recognize(source)
                guard !Task.isCancelled else { return }
                text = result
                hasResult = true
            } catch {
                guard !Task.isCancelled else { return }
                self.error = error.localizedDescription
            }
            task = nil
        }
    }

    private func cancel() {
        task?.cancel()
        task = nil
    }

    private func clear() {
        cancel()
        error = nil
        hasResult = false
        text = ""
    }
}
