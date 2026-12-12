/**
 * [INPUT]: 排列页明确请求识别后，LayoutBackend 读取实际镜像关系，AdvancedDisplayAPI 定位可用桌面。
 * [OUTPUT]: LayoutIdentification 按画布编号短暂展示屏幕名称和镜像编号。LayoutBadgeView 复用工具玻璃背景。
 * [POS]: 独立于布局试用。只在按下按钮或 ⌥ 点按时创建浮窗，隐藏时释放全部窗口与计时任务。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct LayoutBadge: Equatable {
    let id: CGDirectDisplayID
    let number: Int
    let name: String
    let mirrors: [Int]
}

@MainActor
final class LayoutIdentification: ObservableObject {
    typealias Presenter = (LayoutBadge) -> (() -> Void)?
    @Published private(set) var warning: String?
    private let read: () throws -> LayoutDraft
    private let present: Presenter
    private var dismissals: [() -> Void] = []
    private var timeout: Task<Void, Never>?

    convenience init() {
        self.init(read: LayoutBackend.system.read, present: Self.window)
    }

    init(read: @escaping () throws -> LayoutDraft, present: @escaping Presenter) {
        self.read = read
        self.present = present
    }

    func show(_ draft: LayoutDraft, only id: CGDirectDisplayID? = nil, duration: Duration = .seconds(3)) {
        hide()
        guard let live = try? read(), live.screens.elementsEqual(draft.screens, by: {
            $0.id == $1.id && $0.uuid == $1.uuid
        }) else {
            warning = "屏幕已变更或无法读取。请重新读取布局。"
            return
        }
        // 草稿中尚未试用的扩展屏可能仍在镜像。只在真实桌面上放置一份编号。
        for desktop in live.desktops {
            let copies = live.screens.filter { $0.mirror == desktop.id }
            if let id, id != desktop.id && !copies.contains(where: { $0.id == id }) { continue }
            let badge = LayoutBadge(id: desktop.id, number: live.number(desktop),
                                    name: desktop.name, mirrors: copies.map { live.number($0) })
            if let close = present(badge) { dismissals.append(close) }
        }
        guard !dismissals.isEmpty else {
            warning = "找不到可显示编号的桌面。"
            return
        }
        timeout = Task {
            do { try await Task.sleep(for: duration) } catch { return }
            hide()
        }
    }

    func hide() {
        timeout?.cancel()
        timeout = nil
        dismissals.forEach { $0() }
        dismissals.removeAll()
        warning = nil
    }

    // ---- 浮窗不接收鼠标，不改变键盘焦点。只采用系统当前的可见区域。 ----
    private static func window(_ badge: LayoutBadge) -> (() -> Void)? {
        guard CGDisplayIsActive(badge.id) == 1, CGDisplayIsAsleep(badge.id) == 0,
              let area = AdvancedDisplayAPI.screen(badge.id)?.visibleFrame, !area.isEmpty else { return nil }
        let size = CGSize(width: min(340, area.width), height: min(148, area.height))
        let frame = CGRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2,
                           width: size.width, height: size.height)
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        let content = NSHostingView(rootView: LayoutBadgeView(badge: badge))
        content.sizingOptions = []
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.level = .statusBar
        panel.contentView = content
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
        return {
            panel.orderOut(nil)
            panel.contentView = nil
            panel.close()
        }
    }
}

struct LayoutBadgeView: View {
    let badge: LayoutBadge

    var body: some View {
        VStack(spacing: 4) {
            Text("\(badge.number)").font(.system(size: 56, weight: .semibold, design: .rounded))
            Text(badge.name).font(.title2).lineLimit(1).minimumScaleFactor(0.7)
            if !badge.mirrors.isEmpty {
                let numbers = badge.mirrors.map(String.init).joined(separator: "、")
                Text("镜像副屏 \(numbers)").foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .toolSurface(radius: 26)
    }
}
