/**
 * [INPUT]: Workspace 给出屏幕快照、主屏和分组。ColorController 按 UUID 读软件亮度。DisplayHardware 在串行队列内核对变化量。
 * [OUTPUT]: GroupDisplays 保留直接调节，排除无法唯一识别的同步成员。GroupLevelPlan 按接收屏选择同值或变化量。全屏快捷键按屏独立写入。
 * [POS]: 限于本应用界面和亮度快捷键。脚本、系统与其他应用的写入不会触发连锁操作。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit

struct GroupDisplays {
    private let screens: [DisplayInfo]
    let online: Set<String>
    let primary: String?

    init(_ screens: [DisplayInfo]) {
        self.screens = screens
        let byUUID = Dictionary(grouping: screens, by: \.uuid)
        let byID = Dictionary(grouping: screens, by: \.id)
        online = Set(screens.filter {
            !$0.uuid.isEmpty && byUUID[$0.uuid]?.count == 1 && byID[$0.id]?.count == 1
        }.map(\.uuid))
        let marked = screens.filter(\.primary)
        primary = marked.count == 1 && online.contains(marked[0].uuid) ? marked[0].uuid : nil
    }

    func label(_ name: String, uuid: String) -> String {
        let title = name + " · " + uuid.suffix(6)
        if online.contains(uuid) { return title + (uuid == primary ? "（主屏）" : "") }
        return title + (screens.contains { $0.uuid == uuid } ? "（标识冲突）" : "（离线）")
    }

    func members(for id: CGDirectDisplayID, control: DisplayGroup.Control, groups: [DisplayGroup]) -> [DisplayInfo] {
        guard let plan = plan(for: id, control: control, groups: groups) else { return [] }
        return [plan.source] + plan.receivers.map(\.display)
    }

    func plan(for id: CGDirectDisplayID, control: DisplayGroup.Control, groups: [DisplayGroup]) -> GroupLevelPlan? {
        let selected = screens.filter { $0.id == id }
        guard selected.count == 1, let source = selected.first else { return nil }
        let targets = DisplayGroup.distribution(groups, from: source.uuid, control: control,
                                                online: online, primary: primary)
        let receivers = screens.compactMap { display -> GroupLevelPlan.Receiver? in
            guard display.id != id, let method = targets[display.uuid] else { return nil }
            return (display, method)
        }
        return GroupLevelPlan(source: source, receivers: receivers)
    }
}

// MARK: - 一次调节只生成一份接收名单。来源按实际差值分发，接收屏各自限幅。
struct GroupLevelPlan {
    typealias Receiver = (display: DisplayInfo, method: DisplayGroup.Method)
    let source: DisplayInfo
    let receivers: [Receiver]

    private var needsDelta: Bool { receivers.contains { $0.method == .delta } }

    func dim(_ value: Double, read: (DisplayInfo) -> Double?, write: (DisplayInfo, Double) -> Void) {
        guard value.isFinite else { return }
        var delta = 0.0
        if needsDelta {
            guard let before = read(source), (0...1).contains(before) else { return }
            if before != value {
                write(source, value)
                guard let after = read(source), (0...1).contains(after) else { return }
                delta = after - before
            }
        } else {
            write(source, value)
        }
        for (display, method) in receivers {
            switch method {
            case .absolute: write(display, value)
            case .delta:
                guard delta != 0, let before = read(display),
                      let next = try? LevelAdjustment.offset(delta).target(from: before), next != before else { continue }
                write(display, next)
            }
        }
    }

    @MainActor
    func hardware(_ value: Double, apply: (DisplayInfo, LevelAdjustment) async throws -> Double) async throws {
        guard (0...1).contains(value) else { throw HardwareError.range }
        let delta = try await apply(source, needsDelta ? .measure(value) : .absolute(value))
        var failures = [String]()
        for (display, method) in receivers {
            if method == .delta && delta == 0 { continue }
            do {
                _ = try await apply(display, method == .delta ? .offset(delta) : .absolute(value))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                failures.append("\(display.name) · \(error.localizedDescription)")
            }
        }
        if !failures.isEmpty { throw SyncIssue(errorDescription: failures.joined(separator: "\n")) }
    }

    private struct SyncIssue: LocalizedError {
        let errorDescription: String?
    }
}

extension Workspace {
    func members(for id: CGDirectDisplayID, control: DisplayGroup.Control) -> [DisplayInfo] {
        GroupDisplays(screens).members(for: id, control: control, groups: groups)
    }

    func dim(_ display: DisplayInfo, to value: Double) {
        dim(display.id, to: value)
    }

    func dim(_ id: CGDirectDisplayID, to value: Double) {
        guard let plan = GroupDisplays(screens).plan(for: id, control: .dimming, groups: groups) else { return }
        let controller = ColorController.shared
        plan.dim(value, read: { controller.brightness(for: $0.id, expectedUUID: $0.uuid) }) { display, next in
            controller.setBrightness(next, for: display.id)
        }
    }

    func adjustTone(_ id: CGDirectDisplayID, channel: WritableKeyPath<ToneSettings, Double>, value: Double) {
        let controller = ColorController.shared
        for target in members(for: id, control: .tone) where controller.trialID != target.id {
            var tone = controller.settings(for: target.id)
            tone[keyPath: channel] = value
            controller.apply(tone, to: target.id)
        }
    }

    func setLevel(_ level: Double, feature: DDCFeature, on id: CGDirectDisplayID,
                  synchronize: Bool = true) async throws {
        let control: DisplayGroup.Control
        switch feature {
        case .brightness: control = .backlight
        case .contrast: control = .contrast
        case .volume: control = .volume
        default: throw HardwareError.unsupported
        }
        guard let plan = GroupDisplays(screens).plan(for: id, control: control,
                                                    groups: synchronize ? groups : []) else {
            throw HardwareError.noDevice
        }
        try await plan.hardware(level) { display, adjustment in
            guard DisplayCatalog.identity(display.id) == display.uuid else { throw HardwareError.noDevice }
            let delta = try await DisplayHardware.adjustLevel(adjustment, feature: feature, for: display.id,
                                                              expectedUUID: display.uuid)
            if feature == .brightness { backlightChanges.send(display.id) }
            return delta
        }
    }

    func matchMode(from reference: DisplayInfo, to target: DisplayInfo) -> DisplayMode? {
        func width(_ screen: DisplayInfo) -> Double {
            let mm = CGDisplayScreenSize(screen.id)
            return Int(CGDisplayRotation(screen.id)) % 180 == 0 ? mm.width : mm.height
        }
        return ScaleMatch.closest(reference: reference.current, referenceMM: width(reference),
                                  target: target, targetMM: width(target))
    }
}
