/**
 * [INPUT]: 文件选择器返回本地地址。用户点击粘贴后，系统剪贴板提供图片字节。
 * [OUTPUT]: ScanImagePicker 把 TextScanSource 交给当前页面，选择取消时保留页面结果。
 * [POS]: 文字与二维码识别共用的输入边界。剪贴板中的地址不会触发文件读取或网络请求。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct ScanImagePicker: View {
    @Binding var error: String?
    let start: (TextScanSource) -> Void
    @State private var choosing = false

    var body: some View {
        HStack(spacing: 10) { buttons }
            .fileImporter(isPresented: $choosing, allowedContentTypes: [.image]) { result in
                switch result {
                case .success(let url): start(.file(url))
                case .failure(let failure):
                    if (failure as? CocoaError)?.code != .userCancelled { error = TextScanError.invalidImage.rawValue }
                }
            }
    }

    @ViewBuilder private var buttons: some View {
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
}
