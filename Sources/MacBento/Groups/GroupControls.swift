/**
 * [INPUT]: Workspace 给出屏幕快照、主屏和分组。硬件操作复用 DisplayHardware 的串行队列。
 * [OUTPUT]: GroupDisplays 保留直接调节，排除无法唯一识别的同步成员。全屏快捷键按屏独立写入，避免重复调整组员。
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
        let selected = screens.filter { $0.id == id }
        guard selected.count == 1, let source = selected.first else { return [] }
        let targets = DisplayGroup.targets(groups, from: source.uuid, control: control, online: online, primary: primary)
        return [source] + screens.filter { $0.id != id && targets.contains($0.uuid) }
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
        for target in members(for: id, control: .dimming) {
            ColorController.shared.setBrightness(value, for: target.id)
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
        let targets = synchronize ? members(for: id, control: control) : screens.filter { $0.id == id }
        guard !targets.isEmpty else { throw HardwareError.noDevice }
        var failures = [String]()
        for display in targets {
            do {
                guard DisplayCatalog.identity(display.id) == display.uuid else { throw HardwareError.noDevice }
                try await DisplayHardware.setLevel(level, feature: feature, for: display.id, expectedUUID: display.uuid)
                if feature == .brightness { backlightChanges.send(display.id) }
            } catch {
                if display.id == id { throw error }
                failures.append("\(display.name) · \(error.localizedDescription)")
            }
        }
        if !failures.isEmpty { throw SyncIssue(errorDescription: failures.joined(separator: "\n")) }
    }

    private struct SyncIssue: LocalizedError {
        let errorDescription: String?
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
