/**
 * [INPUT]: 用户输入文字或用 ScanImagePicker 选择图片或框选屏幕。TextScanner 交付二维码图片或多条文字。
 * [OUTPUT]: QRCodePanel 展示整倍数预览。用户可导出 PNG、复制图片或逐条复制纯文本。
 * [POS]: TextScan 的二维码页面。只响应用户操作，不打开识别出的链接，离开后清空输入和结果。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct QRCodePanel: View {
    @Environment(\.displayScale) private var displayScale
    @State private var scanner = TextScanner()
    @State private var reading = false
    @State private var text = ""
    @State private var code: QRCodeImage?
    @State private var results: [String] = []
    @State private var task: Task<Void, Never>?
    @State private var error: String?
    @State private var notice: String?

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Label("二维码", systemImage: "qrcode").font(.headline)
                Spacer()
                Picker("二维码操作", selection: $reading) {
                    Text("生成").tag(false)
                    Text("识别").tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 174)
            }
            if reading { reader } else { generator }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange).frame(maxWidth: .infinity, alignment: .leading)
            } else if let notice {
                Label(notice, systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            Label("只在本机转换。离开页面后清空输入和结果。", systemImage: "lock")
                .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(22)
        .background(Color(nsColor: .windowBackgroundColor))
        .onChange(of: reading) { cancel() }
        .onChange(of: text) {
            code = nil
            cancel()
        }
        .onDisappear {
            cancel()
            text = ""
            code = nil
            results = []
        }
    }

    private var generator: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("文字或网址").font(.headline)
                    Spacer()
                    Button("清空") { text = "" }.disabled(text.isEmpty)
                }
                TextEditor(text: $text)
                    .accessibilityLabel("文字或网址")
                    .font(.body).lineSpacing(5)
                    .scrollContentBackground(.hidden).padding(10)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.1)))
                    .disabled(task != nil)
                Text("\(text.utf8.count) / \(QRCodeImage.maxBytes) 字节 · UTF-8")
                    .font(.callout).monospacedDigit().foregroundStyle(.secondary)
                if task == nil {
                    Button("生成二维码", systemImage: "qrcode") { generate() }
                        .buttonStyle(.borderedProminent).disabled(text.isEmpty || code != nil)
                } else {
                    progress
                }
            }
            VStack(spacing: 14) {
                preview
                HStack(spacing: 8) {
                    Button("复制图片") { copyImage() }
                    Button("导出 PNG…") { saveImage() }
                }
                .disabled(code == nil)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .toolSurface(radius: 18)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var preview: some View {
        ZStack {
            if let code {
                let cells = CGFloat(code.gridSize)
                let side = max(1, floor(208 * displayScale / cells)) * cells / displayScale
                Image(decorative: code.image, scale: 1)
                    .resizable().interpolation(.none)
                    .frame(width: side, height: side)
                    .accessibilityLabel("已生成的二维码")
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "qrcode").font(.system(size: 44))
                    Text("二维码预览")
                }.foregroundStyle(.gray)
            }
        }
        .frame(width: 212, height: 212)
        .background(.white, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.black.opacity(0.08)))
    }

    private var reader: some View {
        VStack(spacing: 16) {
            HStack {
                Text("从图片识别").font(.headline)
                Spacer()
                if task == nil {
                    ScanImagePicker(error: $error, start: read)
                } else {
                    progress
                }
            }
            if results.isEmpty {
                ContentUnavailableView("框选屏幕、选择或粘贴图片", systemImage: "qrcode.viewfinder",
                                       description: Text("可识别多个二维码。框选图像不保存。网址只显示为文字。"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack {
                    Text("识别到 \(results.count) 条文字").foregroundStyle(.secondary)
                    Spacer()
                    Button("清空") { results = []; cancel() }
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(Array(results.enumerated()), id: \.offset) { index, value in
                            HStack(alignment: .top, spacing: 12) {
                                Text(verbatim: value).textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Button("复制") { copyResult(value, at: index) }
                            }
                            .padding(14)
                            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
                        }
                    }
                }
            }
        }
    }

    private var progress: some View {
        HStack {
            ProgressView().controlSize(.small)
            Text(reading ? "正在识别…" : "正在生成…").foregroundStyle(.secondary)
            Button("取消") { cancel() }
        }
    }

    // MARK: - 切换操作后，过期请求不得覆盖当前结果。
    private func cancel() {
        task?.cancel()
        task = nil
        error = nil
        notice = nil
    }

    private func generate() {
        let value = text
        run({ try await scanner.generateQRCode(value) }) { code = $0 }
    }

    private func read(_ source: TextScanSource) {
        results = []
        run({ try await scanner.readQRCodes(source) }) { results = $0 }
    }

    private func run<Result>(_ request: @escaping @MainActor () async throws -> Result,
                             apply: @escaping @MainActor (Result) -> Void) {
        cancel()
        task = Task {
            do {
                let result = try await request()
                guard !Task.isCancelled else { return }
                apply(result)
            } catch {
                guard !Task.isCancelled else { return }
                self.error = error.localizedDescription
            }
            task = nil
        }
    }

    // MARK: - 预览、复制、导出共用同一次编码。
    private func copyImage() {
        guard let code else { return }
        let board = NSPasteboard.general
        board.clearContents()
        error = board.setData(code.png, forType: .png) ? nil : "无法复制图片。"
        notice = error == nil ? "已复制二维码图片。" : nil
    }

    private func copyResult(_ value: String, at index: Int) {
        let board = NSPasteboard.general
        board.clearContents()
        error = board.setString(value, forType: .string) ? nil : "无法复制文字。"
        notice = error == nil ? "已复制第 \(index + 1) 条文字。" : nil
    }

    private func saveImage() {
        guard let code else { return }
        let save = NSSavePanel()
        save.allowedContentTypes = [.png]
        save.nameFieldStringValue = "MacBento QR.png"
        guard save.runModal() == .OK, let url = save.url else { return }
        do {
            try code.png.write(to: url, options: .atomic)
            error = nil
            notice = "已导出 \(url.lastPathComponent)。"
        } catch { self.error = error.localizedDescription }
    }
}
