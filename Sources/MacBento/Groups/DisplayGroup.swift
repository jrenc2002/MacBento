/**
 * [INPUT]: 使用组默认来源、各同步项目的可选名单与变化量开关、唯一在线 UUID 和主屏。
 * [OUTPUT]: DisplayGroup 对每项单独判断来源与接收屏幕。重叠时同值优先。ScaleMatch 按逻辑点密度选择最接近的显示模式。
 * [POS]: 纯值层不访问硬件。组可以重叠，目标不再转发给其他组。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct DisplayGroup: Codable, Identifiable, Equatable {
    enum Control: String, Codable, CaseIterable {
        case dimming, backlight, contrast, volume, tone
        var supportsDelta: Bool { self != .tone }

        var title: String {
            switch self {
            case .dimming: "软件亮度"
            case .backlight: "硬件亮度"
            case .contrast: "硬件对比度"
            case .volume: "显示器音量"
            case .tone: "色温、明暗曲线和通道增益"
            }
        }
    }

    // 自定名单只含明确选择的成员。空名单不会回退到整组。
    struct Route: Codable, Equatable {
        var sources: Set<String>
        var receivers: Set<String>
        var primaryOnly = false

        var hasPair: Bool {
            !sources.isEmpty && !receivers.isEmpty && (sources.count > 1 || sources != receivers)
        }
    }

    let id: UUID
    var name: String
    var members: [String: String]
    var source: String?
    var enabled = true
    var requireAll = false
    var controls: Set<Control> = [.dimming]
    private var routes: [String: Route]?
    private var deltaControls: Set<Control>?

    init(name: String, members: [String: String] = [:]) {
        id = UUID()
        self.name = name
        self.members = members
    }

    subscript(route control: Control) -> Route? {
        get { routes?[control.rawValue] }
        set {
            if routes == nil, newValue != nil { routes = [:] }
            routes?[control.rawValue] = newValue
            if routes?.isEmpty == true { routes = nil }
        }
    }

    // 同步方式与来源名单独立。旧组没有此字段，仍按同值同步。
    subscript(delta control: Control) -> Bool {
        get { control.supportsDelta && deltaControls?.contains(control) == true }
        set {
            if newValue && control.supportsDelta {
                if deltaControls == nil { deltaControls = [] }
                deltaControls?.insert(control)
            } else {
                deltaControls?.remove(control)
                if deltaControls?.isEmpty == true { deltaControls = nil }
            }
        }
    }

    var defaultRoute: Route {
        let all = Set(members.keys)
        return Route(sources: source.map { [$0] } ?? all, receivers: all)
    }

    mutating func setMember(_ uuid: String, name: String?) {
        members[uuid] = name
        guard name == nil else { return }
        if source == uuid { source = nil }
        for control in Control.allCases where self[route: control] != nil {
            self[route: control]?.sources.remove(uuid)
            self[route: control]?.receivers.remove(uuid)
        }
    }

    private func eligible(_ control: Control, online: Set<String>, primary: String?) -> Route? {
        guard enabled, controls.contains(control) else { return nil }
        let present = online.intersection(members.keys)
        guard present.count >= 2, !requireAll || present.count == members.count else { return nil }
        var rule = self[route: control] ?? defaultRoute
        rule.sources.formIntersection(present)
        rule.receivers.formIntersection(present)
        if rule.primaryOnly {
            guard let primary, rule.sources.contains(primary) else { return nil }
            rule.sources = [primary]
        }
        return rule.hasPair ? rule : nil
    }

    func active(online: Set<String>, primary: String? = nil) -> Bool {
        controls.contains { eligible($0, online: online, primary: primary) != nil }
    }

    static func targets(_ groups: [Self], from uuid: String, control: Control,
                        online: Set<String>, primary: String? = nil) -> Set<String> {
        Set(distribution(groups, from: uuid, control: control, online: online, primary: primary).keys)
    }

    enum Method { case absolute, delta }

    static func distribution(_ groups: [Self], from uuid: String, control: Control,
                             online: Set<String>, primary: String?) -> [String: Method] {
        guard online.contains(uuid) else { return [:] }
        var result: [String: Method] = [uuid: .absolute]
        for group in groups where group.members[uuid] != nil {
            guard let rule = group.eligible(control, online: online, primary: primary),
                  rule.sources.contains(uuid) else { continue }
            let method: Method = group[delta: control] ? .delta : .absolute
            for receiver in rule.receivers where result[receiver] != .absolute {
                result[receiver] = method
            }
        }
        return result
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
        return target.scaleSteps.min {
            abs(Double($0.width) - desired) < abs(Double($1.width) - desired)
        }
    }
}
