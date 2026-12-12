/**
 * [INPUT]: 接收已连接的屏幕快照与用户新选的模式。
 * [OUTPUT]: ModeTrial 在 15 秒内接受确认，否则恢复原模式。
 * [POS]: 窗口和菜单共享一个试用时钟。切换视图、显示器热插拔不会终止计时。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit

@MainActor
final class ModeTrial: ObservableObject {
    @Published private(set) var remaining = 0
    @Published var error: String?
    private var original: (DisplayInfo, CGDisplayMode)?
    private var deadline: Task<Void, Never>?
    var pending: Bool { remaining > 0 }

    func preview(_ mode: DisplayMode, on display: DisplayInfo) {
        guard !pending, display.current != mode else { return }
        let id = display.id
        guard DisplayCatalog.identity(id) == display.uuid,
              let previous = CGDisplayCopyDisplayMode(id),
              let next = DisplayCatalog.available(id).first(where: { DisplayMode($0) == mode }) else {
            error = "该模式已不可用。请刷新显示器列表。"
            return
        }
        guard CGDisplaySetDisplayMode(id, next, nil) == .success else {
            error = "系统拒绝切换显示模式。"
            return
        }
        original = (display, previous)
        remaining = 15
        deadline = Task { [weak self] in
            for _ in 0..<15 {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard let self, !Task.isCancelled else { return }
                self.remaining -= 1
            }
            self?.revert()
        }
    }

    func keep() {
        deadline?.cancel()
        deadline = nil
        original = nil
        remaining = 0
    }

    func revert() {
        guard let (screen, mode) = original else { return }
        keep()
        guard DisplayCatalog.identity(screen.id) == screen.uuid else { return }
        if CGDisplaySetDisplayMode(screen.id, mode, nil) != .success {
            error = "未能恢复原模式，请打开系统设置检查显示器。"
        }
    }
}
