/**
 * [INPUT]: 仅成功的文件截图替换最近记录。面板与菜单接收置顶或关闭请求。PinDecoder 串行读取指定文件。
 * [OUTPUT]: PinnedCaptures 让标注和置顶共用最近截图的只读身份。最多三个浮窗可单独缩放、调透明度和复制预览。
 * [POS]: 截屏与录屏共用的图片置顶入口。关闭时释放视图，全部关闭后丢弃迟到的解码结果。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import SwiftUI

@MainActor
final class PinnedCaptures: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = PinnedCaptures()
    static let capacity = 3
    @Published private var windows: [NSPanel] = []
    @Published private(set) var recent: PinnedImage?
    @Published private var picker: NSOpenPanel?
    @Published private var task: Task<Void, Never>?
    private let decoder = PinDecoder()

    var count: Int { windows.count }
    var hasRecent: Bool { recent != nil }
    var hasPins: Bool { !windows.isEmpty || task != nil }
    var loading: Bool { task != nil }
    var canPin: Bool { picker == nil && !loading && count < Self.capacity }

    func remember(_ file: URL, plan: CapturePlan, exitCode: Int32, cancelled: Bool) {
        guard plan.directory == .picturesDirectory, exitCode == 0, !cancelled else { return }
        // 新截图在登记前被移走时也要清空旧记录，防止意外展示上一次的内容。
        recent = PinnedImage(screenshot: file)
    }

    func pinRecent() {
        guard let recent else { return }
        open(recent)
    }

    func chooseImage() {
        guard canPin, idle() else { return }
        let panel = NSOpenPanel()
        panel.title = "选择要置顶的图片"
        panel.prompt = "置顶"
        panel.allowedContentTypes = PinnedImage.formats
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.resolvesAliases = false
        picker = panel
        NSApp.activate()
        panel.begin { [weak self, weak panel] result in
            guard let self, let panel, self.picker === panel else { return }
            self.picker = nil
            if result == .OK, let url = panel.url { self.open(PinnedImage(url)) }
        }
    }

    private func open(_ source: PinnedImage) {
        guard canPin, idle() else { return }
        task = Task { [weak self, decoder] in
            do {
                let image = try await decoder.read(source)
                guard !Task.isCancelled, let self else { return }
                self.task = nil
                guard self.idle(), let window = self.attach(image) else { return }
                NSApp.activate()
                window.center()
                if let previous = self.windows.dropLast().last, previous.isVisible {
                    window.cascadeTopLeft(from: NSPoint(x: previous.frame.minX + 22, y: previous.frame.maxY - 22))
                }
                window.makeKeyAndOrderFront(nil)
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.task = nil
                self.report(error)
            }
        }
    }

    // MARK: - 选择和解码期间可从快捷键开始录屏。显示前再核对，避免把新图片放进录屏。
    private func idle() -> Bool {
        if CaptureController.shared.action == nil { return true }
        report(PinError.busy)
        return false
    }

    private func report(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "未能置顶图片"
        alert.informativeText = error.localizedDescription
        NSApp.activate()
        alert.runModal()
    }

    // MARK: - 登记与显示分离。关闭通知同步移除窗口，图片不进入系统窗口恢复清单。
    func attach(_ image: CGImage) -> NSPanel? {
        guard canPin else { return nil }
        let window = PinPanel(image: image)
        window.delegate = self
        windows.append(window)
        return window
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? PinPanel else { return }
        window.delegate = nil
        window.contentView = nil
        windows.removeAll { $0 === window }
    }

    func closeAll() {
        task?.cancel()
        task = nil
        picker?.cancel(nil)
        picker = nil
        windows.forEach { $0.close() }
    }
}

@MainActor
private final class PinPanel: NSPanel {
    init(image: CGImage) {
        let scale = min(1, 600 / CGFloat(image.width), 440 / CGFloat(image.height))
        let frame = CGRect(x: 0, y: 0, width: max(292, CGFloat(image.width) * scale),
                           height: max(110, CGFloat(image.height) * scale) + 48)
        super.init(contentRect: frame, styleMask: [.titled, .closable, .resizable, .utilityWindow],
                   backing: .buffered, defer: false)
        title = "置顶图片"
        isReleasedWhenClosed = false
        isRestorable = false
        isExcludedFromWindowsMenu = true
        isMovableByWindowBackground = true
        isFloatingPanel = true
        hidesOnDeactivate = false
        level = .floating
        collectionBehavior = [.fullScreenAuxiliary]
        contentMinSize = CGSize(width: 266, height: 128)
        let view = NSHostingView(rootView: PinContent(image: image) { [weak self] value in
            self?.alphaValue = value
        })
        view.sizingOptions = []
        contentView = view
    }

    override func cancelOperation(_ sender: Any?) { close() }
}

struct PinContent: View {
    let image: CGImage
    let setOpacity: (Double) -> Void
    @State private var opacity = 1.0
    @State private var result: Bool?

    var body: some View {
        VStack(spacing: 0) {
            Image(decorative: image, scale: 1)
                .resizable().scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack(spacing: 10) {
                Image(systemName: "circle.lefthalf.filled").foregroundStyle(.secondary)
                Slider(value: $opacity, in: 0.2...1, step: 0.05)
                    .accessibilityLabel("不透明度")
                    .onChange(of: opacity) { setOpacity(opacity) }
                Text(opacity, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit().frame(width: 42, alignment: .trailing)
                Button {
                    guard let data = PinnedImage.png(image) else { result = false; return }
                    let board = NSPasteboard.general
                    board.clearContents()
                    result = board.setData(data, forType: .png)
                } label: {
                    Text(result.map { $0 ? "已复制" : "复制失败" } ?? "复制预览").frame(minWidth: 56)
                }
                .help("复制预览像素，不包含窗口和透明度设置。")
            }
            .padding(.horizontal, 12).frame(height: 47)
        }
    }
}
