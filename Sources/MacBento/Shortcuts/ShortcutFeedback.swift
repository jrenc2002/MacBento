/**
 * [INPUT]: ShortcutController 提供标题、图标、可选读数和受调节屏幕。FeedbackOptions 提供选屏、位置及外观规则。
 * [OUTPUT]: ShortcutFeedback 在所选屏幕短暂显示原始标题与可选读数，复用 toolSurface 的系统玻璃和辅助功能外观。
 * [POS]: Shortcuts 唯一的浮窗。仅在请求时选屏，连按复用无焦点面板。隐藏时释放计时任务、面板和托管视图。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct FeedbackReading {
    static let segments = 16
    let value: Double
    var filled: Int { Int((value * Double(Self.segments)).rounded()) }

    init?(_ value: Double?) {
        guard let value, value.isFinite else { return nil }
        self.value = min(1, max(0, value))
    }
}

@MainActor
final class ShortcutFeedback {
    private var panel: NSPanel?
    private var dismissal: Task<Void, Never>?

    func show(symbol: String, title: String, value: Double?, displayID: CGDirectDisplayID? = nil) {
        let defaults = UserDefaults.standard
        let target = defaults.string(forKey: FeedbackTarget.key).flatMap(FeedbackTarget.init(rawValue:)) ?? .pointer
        let placement = defaults.string(forKey: FeedbackPlacement.key).flatMap(FeedbackPlacement.init(rawValue:)) ?? .bottom
        let screens = NSScreen.screens
        let desktops = screens.map { screen in
            (id: screen.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID, frame: screen.frame)
        }
        guard let index = target.index(in: desktops, pointer: NSEvent.mouseLocation, displayID: displayID),
              let frame = placement.frame(in: screens[index].visibleFrame) else {
            hide()
            return
        }
        let window = panel ?? makePanel(frame: frame)
        panel = window
        let view = FeedbackView(symbol: symbol, title: title, reading: FeedbackReading(value), size: frame.size)
        if let hosting = window.contentView as? NSHostingView<FeedbackView> {
            hosting.rootView = view
        } else {
            let hosting = NSHostingView(rootView: view)
            hosting.sizingOptions = []
            window.contentView = hosting
        }
        window.setFrame(frame, display: true)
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

    private func makePanel(frame: CGRect) -> NSPanel {
        let window = NSPanel(contentRect: frame,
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
    let symbol: String
    let title: String
    let reading: FeedbackReading?
    let size: CGSize
    var appearance = FeedbackAppearance()

    var body: some View {
        let ideal = FeedbackPlacement.size
        let percentage = reading?.value.formatted(.percent.precision(.fractionLength(0)))
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 24))
                .frame(width: 32)
            VStack(spacing: 6) {
                HStack {
                    Text(title).lineLimit(reading == nil ? 2 : 1).minimumScaleFactor(0.85)
                    Spacer()
                    if let percentage, appearance.percentage {
                        Text(percentage).monospacedDigit().fixedSize()
                    }
                }
                .font(.headline)
                if let reading {
                    if appearance.segmented {
                        HStack(spacing: 2) {
                            ForEach(0..<FeedbackReading.segments, id: \.self) { index in
                                RoundedRectangle(cornerRadius: 1.5)
                                    .fill(index < reading.filled ? Color.accentColor : Color.primary.opacity(0.18))
                            }
                        }
                        .frame(height: 6)
                    } else {
                        ProgressView(value: reading.value).progressViewStyle(.linear)
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .frame(width: ideal.width, height: ideal.height)
        .toolSurface(radius: 20)
        .scaleEffect(size.width / ideal.width)
        .frame(width: size.width, height: size.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(percentage ?? ""))
    }
}
