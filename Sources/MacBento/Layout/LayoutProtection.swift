/**
 * [INPUT]: 监听 AppKit 的屏幕变化与唤醒通知，读取 LayoutSession 的试用期限。
 * [OUTPUT]: LayoutProtection 合并事件，为后台发起的布局恢复提供独立确认窗。
 * [POS]: Layout 的系统事件入口。只通知 LayoutSession，不直接写入显示器。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI
import Combine

@MainActor
final class LayoutProtection {
    static let selectionKey = "layout.protectedPreset"
    private var events: AnyCancellable?
    private var panel: NSPanel?

    func observe(session: LayoutSession) {
        let workspace = NSWorkspace.shared.notificationCenter
        events = Publishers.Merge3(
            NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification),
            workspace.publisher(for: NSWorkspace.didWakeNotification),
            workspace.publisher(for: NSWorkspace.screensDidWakeNotification)
        )
        .receive(on: RunLoop.main)
        .sink { [weak session] _ in session?.scheduleProtection() }
    }

    func present(session: LayoutSession, preset: LayoutPreset) {
        let content = NSHostingView(rootView: LayoutConfirmation(session: session, name: preset.name))
        let window = NSPanel(contentRect: NSRect(origin: .zero, size: content.fittingSize),
                             styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "布局保护"
        window.contentView = content
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.level = .floating
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.center()
        window.orderFrontRegardless()
        panel = window
    }

    func dismiss() {
        panel?.close()
        panel = nil
    }
}

@MainActor
private struct LayoutConfirmation: View {
    @ObservedObject var session: LayoutSession
    let name: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("保留布局「\(name)」？").font(.headline).lineLimit(2)
            if let deadline = session.deadline {
                Text("将在 \(deadline, style: .timer) 后还原并停用保护。").monospacedDigit()
            }
            if let message = session.message { Text(message).foregroundStyle(.orange) }
            HStack {
                Spacer()
                Button("还原并停用") { session.disableProtection() }.keyboardShortcut(.cancelAction)
                Button("保留") { session.finish(keep: true) }.buttonStyle(.borderedProminent)
            }
        }
        .padding(22).frame(width: 360)
    }
}
