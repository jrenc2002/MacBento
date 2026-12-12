/**
 * [INPUT]: 依赖 CoreGraphics 几何类型和系统提供的屏幕标识。
 * [OUTPUT]: LayoutDraft 编辑主屏、位置和镜像。LayoutPreset 精确匹配设备，忽略镜像副屏坐标。
 * [POS]: Layout 的纯计算层。画布和系统事务共用左上角为原点的坐标。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation
import CoreGraphics

struct LayoutScreen: Identifiable, Equatable {
    let id: CGDirectDisplayID
    let uuid: String?
    let name: String
    var frame: CGRect
    var mirror: CGDirectDisplayID?
    var locked = false
}

struct LayoutDraft: Equatable {
    var screens: [LayoutScreen]
    var main: CGDirectDisplayID

    var desktops: [LayoutScreen] { screens.filter { $0.mirror == nil } }

    var isValid: Bool {
        let ids = Set(desktops.map(\.id))
        guard Set(screens.map(\.id)).count == screens.count else { return false }
        return ids.contains(main) && screens.allSatisfy { screen in
            if let source = screen.mirror { return ids.contains(source) }
            let frame = screen.frame
            return !frame.isEmpty && Int32(exactly: frame.minX) != nil && Int32(exactly: frame.minY) != nil
                && (screen.id != main || frame.origin == .zero)
        }
    }

    func canMirror(_ id: CGDirectDisplayID) -> Bool {
        id != main && !screens.contains { $0.mirror == id }
            && screens.contains { $0.id == id && !$0.locked }
    }

    mutating func makeMain(_ id: CGDirectDisplayID) {
        guard let origin = desktops.first(where: { $0.id == id })?.frame.origin else { return }
        main = id
        for i in screens.indices {
            screens[i].frame = screens[i].frame.offsetBy(dx: -origin.x, dy: -origin.y)
        }
    }

    mutating func mirror(_ id: CGDirectDisplayID, from source: CGDirectDisplayID?) {
        guard canMirror(id), let index = screens.firstIndex(where: { $0.id == id }) else { return }
        if let source {
            guard source != id, desktops.contains(where: { $0.id == source }) else { return }
            screens[index].mirror = source
        } else {
            screens[index].mirror = nil
            move(id, to: screens[index].frame.origin, tolerance: 0)
        }
    }

    // 候选位置必须与另一块屏共享一段边，避免指针只能从角点穿过。
    mutating func move(_ id: CGDirectDisplayID, to point: CGPoint, tolerance: CGFloat) {
        guard let index = screens.firstIndex(where: { $0.id == id && $0.mirror == nil }) else { return }
        let size = screens[index].frame.size
        let peers = desktops.filter { $0.id != id }.map(\.frame)
        var choices = [CGPoint]()
        for peer in peers {
            let x = Self.align(point.x, length: size.width, start: peer.minX, end: peer.maxX, tolerance: tolerance)
            let y = Self.align(point.y, length: size.height, start: peer.minY, end: peer.maxY, tolerance: tolerance)
            choices.append(CGPoint(x: x, y: peer.minY - size.height))
            choices.append(CGPoint(x: x, y: peer.maxY))
            choices.append(CGPoint(x: peer.minX - size.width, y: y))
            choices.append(CGPoint(x: peer.maxX, y: y))
        }
        let free = choices.filter { candidate in
            let frame = CGRect(origin: candidate, size: size)
            return !peers.contains { !$0.intersection(frame).isEmpty }
        }
        func distance(_ p: CGPoint) -> CGFloat { hypot(p.x - point.x, p.y - point.y) }
        guard let best = free.min(by: { distance($0) < distance($1) }) else { return }
        screens[index].frame.origin = best
        if id == main { makeMain(main) }
    }

    private static func align(
        _ value: CGFloat, length: CGFloat, start: CGFloat, end: CGFloat, tolerance: CGFloat
    ) -> CGFloat {
        let anchors = [start, (start + end - length) / 2, end - length]
        if let best = anchors.min(by: { abs($0 - value) < abs($1 - value) }), abs(best - value) <= tolerance {
            return best.rounded()
        }
        let overlap = min(48, length / 2, (end - start) / 2)
        return min(end - overlap, max(start + overlap - length, value)).rounded()
    }
}

// ---- 持久化只存设备身份、位置和镜像，不覆盖分辨率 ----
struct LayoutPreset: Codable, Identifiable {
    static let storageKey = "layout.presets"
    private struct Placement: Codable {
        let origin: CGPoint
        let source: String?
    }

    let id: UUID
    let name: String
    private let primary: String
    private let placements: [String: Placement]

    init?(name: String, draft: LayoutDraft) {
        let keys = draft.screens.compactMap(\.uuid)
        guard draft.isValid, Set(keys).count == draft.screens.count else { return nil }
        let byID = Dictionary(uniqueKeysWithValues: zip(draft.screens.map(\.id), keys))
        guard let main = byID[draft.main] else { return nil }
        self.id = UUID()
        self.name = name
        primary = main
        placements = Dictionary(uniqueKeysWithValues: zip(keys, draft.screens.map {
            Placement(origin: $0.frame.origin, source: $0.mirror.flatMap { byID[$0] })
        }))
    }

    func restoring(on current: LayoutDraft) -> LayoutDraft? {
        let keys = current.screens.compactMap(\.uuid)
        guard current.screens.count == placements.count, Set(keys) == Set(placements.keys) else { return nil }
        let byKey = Dictionary(uniqueKeysWithValues: zip(keys, current.screens.map(\.id)))
        guard let main = byKey[primary] else { return nil }
        var draft = current
        draft.main = main
        for (index, key) in keys.enumerated() {
            guard let placement = placements[key] else { return nil }
            let source = placement.source.flatMap { byKey[$0] }
            if placement.source != nil && source == nil { return nil }
            let screen = draft.screens[index]
            if screen.locked && source != screen.mirror { return nil }
            // 系统决定镜像副屏的位置。比较保护布局时只看镜像来源。
            if source == nil { draft.screens[index].frame.origin = placement.origin }
            draft.screens[index].mirror = source
        }
        return draft.isValid ? draft : nil
    }
}
