/**
 * [INPUT]: AppKit 通知报告当前页面所属窗口的遮挡、最小化和关闭。
 * [OUTPUT]: WindowVisibility 向活动监控、电池页、声音页与调音单、铰链角度和 HDR 余量检测报告窗口是否可见。
 * [POS]: 仅挂载期间监听本窗口。视图离开时注销监听，避免在后台持续采样。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct WindowVisibility: NSViewRepresentable {
    let change: (Bool) -> Void

    func makeNSView(context: Context) -> Observer {
        let view = Observer()
        view.change = change
        return view
    }

    func updateNSView(_ view: Observer, context: Context) { view.change = change }

    static func dismantleNSView(_ view: Observer, coordinator: ()) {
        view.detach()
        view.change = nil
    }

    final class Observer: NSView {
        var change: ((Bool) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            detach()
            if let window {
                let center = NotificationCenter.default
                for event in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification,
                              NSWindow.didDeminiaturizeNotification] {
                    center.addObserver(self, selector: #selector(refresh), name: event, object: window)
                }
                center.addObserver(self, selector: #selector(closing), name: NSWindow.willCloseNotification, object: window)
            }
            refresh()
        }

        func detach() { NotificationCenter.default.removeObserver(self) }
        @objc private func closing() { change?(false) }

        @objc private func refresh() {
            // 避免在 SwiftUI 挂载视图的同一轮写入状态。执行时重新核对窗口。
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard let window = self.window else { self.change?(false); return }
                self.change?(window.isVisible && !window.isMiniaturized && window.occlusionState.contains(.visible))
            }
        }
    }
}
