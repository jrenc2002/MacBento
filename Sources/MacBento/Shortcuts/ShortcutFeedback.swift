/**
 * [INPUT]: ShortcutController 给出图标、动作名称和可选读数。
 * [OUTPUT]: ShortcutFeedback 在指针所在屏幕短暂显示读数。
 * [POS]: Shortcuts 唯一的浮窗。连按时复用无焦点面板。隐藏时释放计时任务、面板和托管视图。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
final class ShortcutFeedback {
    private var panel: NSPanel?
    private var dismissal: Task<Void, Never>?

    func show(symbol: String, title: String, value: Double?) {
        let point = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main else {
            return
        }
        let window = panel ?? makePanel()
        panel = window
        let reading = value.flatMap { $0.isFinite ? min(1, max(0, $0)) : nil }
        let view = FeedbackView(symbol: symbol, title: title, value: reading)
        if let hosting = window.contentView as? NSHostingView<FeedbackView> {
            hosting.rootView = view
        } else {
            window.contentView = NSHostingView(rootView: view)
        }
        let bounds = screen.visibleFrame
        window.setFrameOrigin(NSPoint(x: bounds.midX - window.frame.width / 2,
                                      y: bounds.minY + bounds.height * 0.12))
        window.orderFrontRegardless()
        dismissal?.cancel()
        dismissal = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(1.4)) } catch { return }
            self?.hide()
        }
    }

    func hide() {
        dismissal?.cancel()
        dismissal = nil
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
    }

    private func makePanel() -> NSPanel {
        let window = NSPanel(contentRect: CGRect(origin: .zero, size: FeedbackView.size),
                             styleMask: [.nonactivatingPanel, .borderless],
                             backing: .buffered, defer: false)
        window.backgroundColor = .clear
        window.isOpaque = false
        window.level = .statusBar
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.hidesOnDeactivate = false
        return window
    }
}

private struct FeedbackView: View {
    static let size = CGSize(width: 260, height: 78)
    let symbol: String
    let title: String
    let value: Double?

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 24))
                .frame(width: 32)
            VStack(spacing: 6) {
                HStack {
                    Text(title).lineLimit(1)
                    Spacer()
                    if let value {
                        Text(value, format: .percent.precision(.fractionLength(0)))
                            .monospacedDigit()
                    }
                }
                .font(.headline)
                if let value {
                    ProgressView(value: value)
                        .progressViewStyle(.linear)
                        .accessibilityLabel(title)
                }
            }
        }
        .padding(.horizontal, 20)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
    }
}
