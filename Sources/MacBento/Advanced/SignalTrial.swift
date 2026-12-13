/**
 * [INPUT]: SignalTarget 重新核对设备并向系统提交一次应用级配置。SignalChange 判断每次读回。
 * [OUTPUT]: SignalTrial 按连续时钟限时试用、双读确认和核验还原。应用退出时只撤回本次仍生效的请求。
 * [POS]: 与 DisplayTrial 共用试用互斥。独立确认窗不依赖原详情页。结束后释放计时和窗口。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
final class SignalTrial: ObservableObject {
    private(set) static var current: SignalTrial?
    @Published private(set) var seconds = DisplayPreview.timeout
    @Published private(set) var canKeep = false
    @Published private(set) var cancelling = false
    let target: SignalTarget
    private(set) var change: SignalChange
    private let start = ContinuousClock.now
    private var timer: Task<Void, Never>?
    private var panel: NSPanel?

    private init(target: SignalTarget, change: SignalChange) {
        self.target = target
        self.change = change
    }

    static func begin(_ mode: SignalMode, on target: SignalTarget) {
        let trial = DisplayTrial.shared
        guard current == nil, !trial.busy, ColorController.current?.trialID == nil,
              (NSApp?.delegate as? DisplayDelegate)?.hasDisplayPreview != true,
              let change = SignalChange(before: target.link, proposed: mode),
              target.options.contains(mode), trial.reserve(.signal) else {
            trial.issue = "请先结束其他显示设置试用，重新检测可选格式。"
            return
        }
        trial.issue = nil
        let session = SignalTrial(target: target, change: change)
        current = session
        guard target.apply(mode, change: change) else {
            session.finish("系统未接受切换，或显示器、时序及可选格式已发生变化。请重新检测。")
            return
        }
        session.present()
    }

    private func present() {
        let content = NSHostingView(rootView: SignalConfirmation(trial: self))
        let window = NSPanel(contentRect: NSRect(origin: .zero, size: content.fittingSize),
                             styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "确认传输色彩"
        window.contentView = content
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.level = .floating
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.center()
        panel = window
        window.makeKeyAndOrderFront(nil)
        timer = Task { [weak self] in
            while !Task.isCancelled {
                self?.check()
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            }
        }
    }

    func check(keep: Bool = false, cancel: Bool = false) {
        guard Self.current === self else { return }
        let status = target.read()
        let elapsed = start.duration(to: .now)
        let remaining = max(0, DisplayPreview.timeout - Int(elapsed.components.seconds))
        if remaining != seconds { seconds = remaining }
        if cancel || remaining == 0 { cancelling = true }
        let step = change.inspect(status, elapsed: elapsed, cancel: cancel)
        if canKeep != (step == .offer) { canKeep = step == .offer }
        switch step {
        case .wait: break
        case .offer:
            if keep { finish(nil) }
        case .conflict:
            finish("桌面或传输色彩已被更改。已停止试用，保留当前设置。")
        case .revert:
            cancelling = true
            guard target.apply(change.before.active, change: change) else {
                finish(Self.failedRestore)
                return
            }
        case .restored:
            finish("已核实原传输色彩。")
        case .failed:
            finish(Self.failedRestore)
        }
    }

    private static let failedRestore = "无法核实原传输色彩。请在系统设置中检查显示器。"

    static func stopIfNeeded() {
        guard let session = current else { return }
        if let status = session.target.read(), status.active == session.change.proposed {
            _ = session.target.apply(session.change.before.active, change: session.change)
        }
        session.finish(nil)
    }

    private func finish(_ message: String?) {
        guard Self.current === self else { return }
        timer?.cancel()
        timer = nil
        panel?.orderOut(nil)
        panel = nil
        DisplayTrial.shared.issue = message
        DisplayTrial.shared.release(.signal)
        Self.current = nil
    }
}

private struct SignalConfirmation: View {
    @ObservedObject var trial: SignalTrial

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("保留「\(trial.target.display.name)」的传输色彩？").font(.headline).lineLimit(2)
            Text(trial.change.proposed.title).fontWeight(.medium)
            Text(trial.cancelling ? "正在核实原格式…" :
                    "\(trial.seconds) 秒后自动尝试还原。请确认画面正常。")
                .monospacedDigit().foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("还原") { trial.check(cancel: true) }
                    .disabled(trial.cancelling).keyboardShortcut(.cancelAction)
                Button("保留") { trial.check(keep: true) }
                    .disabled(!trial.canKeep).keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 380)
    }
}
