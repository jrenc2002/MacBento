/**
 * [INPUT]: 系统提供在线屏幕与身份。LayoutGuide 计算贴边和网格落点。布局页和启动保护共用原 JSON 存档。
 * [OUTPUT]: LayoutDraft 按列表分配编号，编辑主屏、位置和镜像。LayoutPreset 按非空唯一身份匹配，忽略镜像副屏坐标。Edit 在重命名和删除前核对旧记录。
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

    func number(_ screen: LayoutScreen) -> Int {
        (screens.firstIndex { $0.id == screen.id } ?? 0) + 1
    }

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

    mutating func move(_ id: CGDirectDisplayID, to point: CGPoint, tolerance: CGFloat, grid: LayoutGrid = .off) {
        guard let placement = placement(id, to: point, tolerance: tolerance, grid: grid),
              let index = screens.firstIndex(where: { $0.id == id }) else { return }
        screens[index].frame.origin = placement.frame.origin
        if id == main { makeMain(main) }
    }
}

// ---- 持久化只存设备身份、位置和镜像，不覆盖分辨率 ----
struct LayoutPreset: Codable, Identifiable, Equatable {
    static let storageKey = "layout.presets"
    private struct Placement: Codable, Equatable {
        let origin: CGPoint
        let source: String?
    }

    let id: UUID
    private(set) var name: String
    private let primary: String
    private let placements: [String: Placement]

    init?(name: String, draft: LayoutDraft) {
        let keys = draft.screens.compactMap(\.uuid)
        guard draft.isValid, Set(keys).count == draft.screens.count, !keys.contains("") else { return nil }
        let byID = Dictionary(uniqueKeysWithValues: zip(draft.screens.map(\.id), keys))
        guard let main = byID[draft.main] else { return nil }
        self.id = UUID()
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !self.name.isEmpty else { return nil }
        primary = main
        placements = Dictionary(uniqueKeysWithValues: zip(keys, draft.screens.map {
            Placement(origin: $0.frame.origin, source: $0.mirror.flatMap { byID[$0] })
        }))
    }

    func restoring(on current: LayoutDraft) -> LayoutDraft? {
        let keys = current.screens.compactMap(\.uuid)
        guard !keys.contains(""), current.screens.count == placements.count,
              Set(keys) == Set(placements.keys) else { return nil }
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

    // ---- 存档沿用旧版数组。缺席表示首次使用，损坏或冲突禁止覆盖。 ----
    static func decode(_ data: Data?) -> [Self]? {
        guard let data else { return [] }
        guard let saved = try? JSONDecoder().decode([Self].self, from: data),
              Set(saved.map(\.id)).count == saved.count,
              Set(saved.map(\.name)).count == saved.count else { return nil }
        return saved
    }

    enum Edit {
        case add(LayoutPreset), rename(LayoutPreset, String), remove(LayoutPreset)

        func applying(to saved: [LayoutPreset]) -> [LayoutPreset]? {
            var result = saved
            switch self {
            case .add(let new):
                guard !saved.contains(where: { $0.id == new.id || $0.name == new.name }) else { return nil }
                result.append(new)
            case .rename(let old, let input):
                let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty, !saved.contains(where: { $0.name == name }),
                      let index = saved.firstIndex(of: old) else { return nil }
                result[index].name = name
            case .remove(let old):
                guard let index = saved.firstIndex(of: old) else { return nil }
                result.remove(at: index)
            }
            return result
        }
    }
}
