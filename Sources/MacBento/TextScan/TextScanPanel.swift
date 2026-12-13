/**
 * [INPUT]: ScanImagePicker 提供本地图片或选区单帧，TextScanner 返回中英文识别结果。
 * [OUTPUT]: TextScanPanel 显示可编辑的文字。复制、清空和取消均由用户触发。
 * [POS]: TextScan 的交互边界。离开页面时取消请求并清空，失败时保留上次文字。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import SwiftUI

@MainActor
struct TextScanPanel: View {
    @State private var scanner = TextScanner()
    @State private var task: Task<Void, Never>?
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
                if task != nil {
                    ProgressView().controlSize(.small)
                    Text("正在识别…").foregroundStyle(.secondary)
                    Button("取消") { cancel() }
                }
            }
            if task == nil {
                ScanImagePicker(error: $error, start: start)
                    .frame(maxWidth: .infinity, alignment: .leading)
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
                    ContentUnavailableView("框选屏幕、选择或粘贴图片", systemImage: "photo.on.rectangle",
                                           description: Text("在单块屏幕上拖动框选。松开后识别，按 Esc 取消。"))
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
            Label("仅读取一帧。框选图像不保存。离开页面后清空文字。", systemImage: "lock")
                .font(.callout).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(22)
        .background(Color(nsColor: .windowBackgroundColor))
        .onChange(of: text) { copied = false }
        .onDisappear { clear() }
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
