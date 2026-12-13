/**
 * [INPUT]: 读取整屏浮窗的已绑定路由和画面设置。重开时读取当前桌面编号及独立屏身份。
 * [OUTPUT]: StreamSetup 单独保存原屏 UUID、采集选项和 StreamPreset。只有唯一匹配时才重建请求。
 * [POS]: 不存临时编号、窗口、画面帧或文件。重开沿用 StreamRequest 绑定，不能退回其他屏幕。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics
import Foundation

typealias StreamSetupStore = StreamRecordStore<StreamSetup>

struct StreamSetup: StreamRecord {
    static let storageKey = "stream.pictureSetups"
    static let rates: [Int32] = [15, 24, 30, 60, 120]
    static let lengths = [1280, 1920, 2560, 3840, 5120, 7680]

    let display: UUID
    let fps: Int32
    let maxSide: Int
    let cursor: Bool
    let picture: StreamPreset
    var name: String { picture.name }
    var id: String { picture.id }

    init(name: String, route: StreamRoute, style: StreamImage) throws {
        guard let display = Self.source(of: route) else { throw Issue.source }
        self.display = display
        fps = route.request.fps
        maxSide = route.request.maxSide
        cursor = route.request.cursor
        picture = try StreamPreset(name: name, style: style)
        try validate()
    }

    static func source(of route: StreamRoute) -> UUID? {
        guard case .screen = route.request.source, route.target == nil,
              let value = route.request.displayUUID else { return nil }
        return UUID(uuidString: value)
    }

    func validate() throws {
        try picture.validate()
        guard Self.rates.contains(fps), maxSide == 0 || Self.lengths.contains(maxSide) else { throw Issue.capture }
    }

    func request(screens: [CGDirectDisplayID], identity: (CGDirectDisplayID) -> String?,
                 available: (CGDirectDisplayID) -> Bool) -> StreamRequest? {
        let matches = screens.filter { identity($0).flatMap(UUID.init(uuidString:)) == display }
        guard matches.count == 1, let id = matches.first, available(id),
              let uuid = identity(id), UUID(uuidString: uuid) == display else { return nil }
        return StreamRequest(source: .screen(id), selection: [], available: [],
                             fps: fps, maxSide: maxSide, cursor: cursor)?.bound(display: uuid, owners: [:])
    }

    enum Issue: LocalizedError {
        case source, capture

        var errorDescription: String? {
            switch self {
            case .source: "无法唯一确定原屏。请确认已连接、唤醒并关闭镜像。"
            case .capture: "帧率或长边上限无效。"
            }
        }
    }
}
