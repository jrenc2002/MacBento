/**
 * [INPUT]: 使用显示器 UUID、设定的来源与当前在线列表。
 * [OUTPUT]: DisplayGroup 计算每次调节的直接目标。ScaleMatch 按逻辑点密度选择最接近的显示模式。
 * [POS]: 纯值层不访问硬件。组可以重叠，目标不再转发给其他组。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct DisplayGroup: Codable, Identifiable, Equatable {
    enum Control: String, Codable, CaseIterable {
        case dimming, backlight, contrast, volume, tone
        var title: String {
            switch self {
            case .dimming: "软件亮度"
            case .backlight: "硬件亮度"
            case .contrast: "硬件对比度"
            case .volume: "显示器音量"
            case .tone: "色温、伽马和通道增益"
            }
        }
    }

    let id: UUID
    var name: String
    var members: [String: String]
    var source: String?
    var enabled = true
    var requireAll = false
    var controls: Set<Control> = [.dimming]

    init(name: String, members: [String: String] = [:]) {
        id = UUID()
        self.name = name
        self.members = members
    }

    func active(online: Set<String>) -> Bool {
        guard enabled, source.map(online.contains) ?? true else { return false }
        let present = members.keys.filter(online.contains).count
        return present >= 2 && (!requireAll || present == members.count)
    }

    static func targets(_ groups: [Self], from uuid: String, control: Control, online: Set<String>) -> Set<String> {
        guard online.contains(uuid) else { return [] }
        var result: Set<String> = [uuid]
        for group in groups where group.members[uuid] != nil && group.controls.contains(control) {
            guard group.source == nil || group.source == uuid, group.active(online: online) else { continue }
            result.formUnion(group.members.keys)
        }
        return result.intersection(online)
    }

    static let key = "displayGroups.v1"

    static func load(from defaults: UserDefaults) -> [Self] {
        if let data = defaults.data(forKey: key) {
            return (try? JSONDecoder().decode([Self].self, from: data)) ?? []
        }
        let linked = Set(defaults.stringArray(forKey: "linked") ?? [])
        guard !linked.isEmpty else { return [] }
        return [Self(name: "软件亮度同步", members: Dictionary(uniqueKeysWithValues: linked.map {
            ($0, "显示器 · " + $0.suffix(6))
        }))]
    }
}

enum ScaleMatch {
    static func closest(reference: DisplayMode, referenceMM: Double, target: DisplayInfo,
                        targetMM: Double) -> DisplayMode? {
        guard referenceMM > 0, targetMM > 0, referenceMM.isFinite, targetMM.isFinite else { return nil }
        let desired = Double(reference.width) * targetMM / referenceMM
        let current = target.current
        let aspect = Double(current.width) / Double(current.height)
        return target.choices.filter {
            $0.hiDPI == current.hiDPI && abs(Double($0.width) / Double($0.height) - aspect) < 0.01
        }.min {
            abs(Double($0.width) - desired) < abs(Double($1.width) - desired)
        }
    }
}
