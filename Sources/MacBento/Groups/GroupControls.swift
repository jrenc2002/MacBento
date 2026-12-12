/**
 * [INPUT]: Workspace 给出当前屏、分组和模式试用器。硬件操作复用 DisplayHardware 的串行队列。
 * [OUTPUT]: 单屏操作先写来源屏，再同步在线目标。全屏快捷键按屏独立写入，避免重复调整组员。
 * [POS]: 限于本应用界面和亮度快捷键。脚本、系统与其他应用的写入不会触发连锁操作。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit

extension Workspace {
    func members(for id: CGDirectDisplayID, control: DisplayGroup.Control) -> [DisplayInfo] {
        guard let source = screens.first(where: { $0.id == id }) else { return [] }
        let targets = DisplayGroup.targets(groups, from: source.uuid, control: control, online: Set(screens.map(\.uuid)))
        return [source] + screens.filter { $0.id != id && targets.contains($0.uuid) }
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
