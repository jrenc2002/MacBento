/**
 * [INPUT]: 接收来源、帧率、尺寸限制及当前屏幕 UUID 与窗口所属进程。
 * [OUTPUT]: StreamRequest 绑定来源身份，向整屏方案提供只读 UUID。StreamRoutes 在最后一路暂停或停止时释放采集。
 * [POS]: 纯值路由隔离设备读数和窗口生命周期。继续播放时不得改用另一设备或进程。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics
import Foundation

enum StreamSource: Hashable {
    case screen(CGDirectDisplayID)
    case window(CGWindowID)
    case group(CGDirectDisplayID)

    var display: CGDirectDisplayID? {
        switch self {
        case let .screen(id), let .group(id): return id
        case .window: return nil
        }
    }
}

struct StreamRequest: Hashable {
    let source: StreamSource
    let windows: Set<CGWindowID>
    let fps: Int32
    let maxSide: Int
    let cursor: Bool
    private(set) var displayUUID: String?
    private var windowOwners: [CGWindowID: pid_t] = [:]

    init?(source: StreamSource?, selection: Set<CGWindowID>, available: Set<CGWindowID>,
          fps: Int32, maxSide: Int, cursor: Bool) {
        guard let source else { return nil }
        switch source {
        case .group:
            guard !selection.isEmpty, selection.isSubset(of: available) else { return nil }
            windows = selection
        case .window, .screen:
            windows = []
        }
        self.source = source
        self.fps = fps
        self.maxSide = maxSide
        self.cursor = cursor
    }

    // 创建采集前绑定，继续播放前复核。窗口组必须完整，不能退回整屏。
    func bound(display: String?, owners: [CGWindowID: pid_t]) -> Self? {
        guard (source.display == nil) == (display == nil),
              displayUUID == nil || displayUUID == display,
              windowOwners.isEmpty || windowOwners == owners else { return nil }
        let expected: Set<CGWindowID>
        if case .window(let id) = source { expected = [id] } else { expected = windows }
        guard expected == Set(owners.keys) else { return nil }
        var bound = self
        bound.displayUUID = display
        bound.windowOwners = owners
        return bound
    }
}

struct StreamRoute: Identifiable {
    let id = UUID()
    let request: StreamRequest
    let target: CGDirectDisplayID?
    let title: String
    var paused = false

    var playbackAction: String { paused ? "继续" : "暂停" }
    var playbackSymbol: String { paused ? "play.fill" : "pause.fill" }
    var windowTitle: String { paused ? "已暂停 · \(title)" : title }

    func isConnected(to screens: Set<CGDirectDisplayID>) -> Bool {
        [target, request.source.display].compactMap { $0 }.allSatisfy(screens.contains)
    }
}

struct StreamRoutes {
    private(set) var entries: [StreamRoute] = []

    func outputs(for request: StreamRequest) -> [StreamRoute] {
        entries.filter { !$0.paused && $0.request == request }
    }

    mutating func add(_ route: StreamRoute) {
        entries.append(route)
    }

    mutating func pause(_ id: UUID) -> StreamRequest? {
        guard let index = entries.firstIndex(where: { $0.id == id }), !entries[index].paused else { return nil }
        entries[index].paused = true
        return unused(entries[index].request)
    }

    mutating func resume(_ id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].paused = false
    }

    mutating func remove(_ id: UUID) -> StreamRequest? {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = entries.remove(at: index)
        return removed.paused ? nil : unused(removed.request)
    }

    private func unused(_ request: StreamRequest) -> StreamRequest? {
        entries.contains { !$0.paused && $0.request == request } ? nil : request
    }
}
