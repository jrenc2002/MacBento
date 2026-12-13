/**
 * [INPUT]: Workspace 按需提供桌面、指针、焦点和默认输出名称。DisplayHardware 接收外屏声音请求。
 * [OUTPUT]: VolumeTarget 选定唯一外屏。VolumeKeys 按屏合并连按，只把已核实的结果交回界面。
 * [POS]: 默认输出继续走 AudioController。外屏模式只调节单个显示器，不回退到其他声音通道。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics
import Foundation

enum VolumeTarget: String, CaseIterable {
    case output, matching, pointer, focus, main

    static let key = "shortcuts.volumeTarget"
    static func load(_ defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .output
    }

    var title: String {
        switch self {
        case .output: "当前声音输出"
        case .matching: "与声音输出同名的外屏"
        case .pointer: "鼠标所在外屏"
        case .focus: "焦点窗口所在外屏"
        case .main: "主屏幕（仅限外屏）"
        }
    }

    // MARK: - 先在完整桌面中定位，再排除内建屏。不可把焦点从内屏转移到其他屏幕。
    func display(screens: [DisplayInfo], pointer: @autoclosure () -> CGDirectDisplayID?,
                 focus: () -> CGRect?, bounds: (CGDirectDisplayID) -> CGRect,
                 output: () -> String?) -> DisplayInfo? {
        let selected: [DisplayInfo]
        switch self {
        case .output: return nil
        case .matching:
            let name = output()?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !name.isEmpty else { return nil }
            selected = screens.filter {
                $0.name.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(name) == .orderedSame
            }
        case .pointer, .focus, .main:
            let position: BrightnessTarget = self == .pointer ? .pointer : (self == .focus ? .focus : .main)
            selected = position.displays(screens, pointer: pointer, focus: focus, bounds: bounds)
        }
        guard selected.count == 1, let screen = selected.first, !screen.builtIn,
              screens.filter({ $0.uuid == screen.uuid }).count == 1 else { return nil }
        return screen
    }
}

@MainActor
final class VolumeKeys {
    private struct Queue {
        let id: CGDirectDisplayID
        var waiting: [MonitorAudio] = []

        mutating func take() -> MonitorAudio? {
            guard !waiting.isEmpty else { return nil }
            guard case .volume = waiting[0] else { return waiting.removeFirst() }
            var steps: [Double] = []
            var count = 0
            for command in waiting {
                guard case let .volume(batch) = command else { break }
                steps.append(contentsOf: batch)
                count += 1
            }
            waiting.removeFirst(count)
            return .volume(steps)
        }
    }

    private var queues: [String: Queue] = [:]

    // MARK: - 同一屏幕只启动一个读写循环。静音前后的音量调节不合并。
    func submit(_ command: MonitorAudio, to screen: DisplayInfo,
                perform: (MonitorAudio) async throws -> DDCReading,
                report: (DDCFeature, DDCReading) -> Void) async throws {
        let key = screen.uuid
        if let queue = queues[key] {
            guard queue.id == screen.id else { throw HardwareError.noDevice }
            queues[key]?.waiting.append(command)
            return
        }
        queues[key] = Queue(id: screen.id, waiting: [command])
        defer { queues[key] = nil }
        while let next = queues[key]?.take() {
            try Task.checkCancellation()
            let result = try await perform(next)
            report(next.feature, result)
        }
    }
}
