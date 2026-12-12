/**
 * [INPUT]: 接收屏幕、窗口、窗口组选择及帧率与尺寸限制
 * [OUTPUT]: StreamRequest 区分采集需求，StreamRoutes 记录各路输出与最后一个使用者
 * [POS]: 以纯值区分共享的采集与独立的显示设置，便于在无录屏权限时验证资源回收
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
}

struct StreamRoute: Identifiable {
    let id = UUID()
    let request: StreamRequest
    let target: CGDirectDisplayID?
    let title: String

    func isConnected(to screens: Set<CGDirectDisplayID>) -> Bool {
        [target, request.source.display].compactMap { $0 }.allSatisfy(screens.contains)
    }
}

struct StreamRoutes {
    private(set) var entries: [StreamRoute] = []

    func outputs(for request: StreamRequest) -> [StreamRoute] {
        entries.filter { $0.request == request }
    }

    mutating func add(_ route: StreamRoute) {
        entries.append(route)
    }

    // 只有最后一个窗口关闭时才归还应停止的采集请求。
    mutating func remove(_ id: UUID) -> StreamRequest? {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = entries.remove(at: index)
        return entries.contains(where: { $0.request == removed.request }) ? nil : removed.request
    }
}
