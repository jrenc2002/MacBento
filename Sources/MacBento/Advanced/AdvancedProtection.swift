/**
 * [INPUT]: ModePreferences 按 UUID 存储可选值。AdvancedCapabilities 给出当前读数及可写性。
 * [OUTPUT]: 为 ModeRecovery 选择下一项。DisplayTrial 试用前撤下单项，读回确认后再保存。高级页按能力展示开关。
 * [POS]: 与分辨率和刷新率共用保护记录与事件。没有独立定时器。更换设备或能力缺失时不猜测目标。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

extension ModeProtection {
    func nextAppearance(in state: AdvancedCapabilities) -> AdvancedSetting? {
        if let rotation, let current = state.angle, state.canRotate,
           DisplayAdjustment.angles.contains(rotation), DisplayAdjustment.angles.contains(current),
           current != rotation { return .rotation(rotation) }
        if let hdr, let current = state.hdr, state.canSetHDR, current != hdr { return .hdr(hdr) }
        return nil
    }
}

extension ModePreferences {
    // 只移除值仍与本次请求相同的单项。保留其他项目和试用期间来自命令行的修改。
    func suspend(_ request: AdvancedSetting, for uuid: String) -> Bool {
        var rule = self[uuid]
        switch request {
        case .rotation(let angle) where rule.rotation == angle && DisplayAdjustment.angles.contains(angle):
            rule.rotation = nil
        case .hdr(let on) where rule.hdr == on:
            rule.hdr = nil
        default: return false
        }
        self[uuid] = rule
        return true
    }

    func acceptAppearance(_ confirmed: AdvancedSetting, for uuid: String, recovering: Bool = false) {
        var rule = self[uuid]
        switch confirmed {
        case .rotation(let angle) where DisplayAdjustment.angles.contains(angle) && (rule.rotation == nil) == recovering:
            rule.rotation = angle
        case .hdr(let on) where (rule.hdr == nil) == recovering:
            rule.hdr = on
        default: return
        }
        self[uuid] = rule
    }
}

extension AdvancedSetting {
    var protectedName: String? {
        switch self {
        case .rotation(let angle): "旋转 \(angle)°"
        case .hdr(let enabled): enabled ? "开启 HDR" : "关闭 HDR"
        default: nil
        }
    }
}

@MainActor
struct AdvancedProtection: View {
    let screen: DisplayInfo
    let state: AdvancedCapabilities
    @ObservedObject var trial: ModeTrial
    let update: () -> Void
    @State private var error: String?

    var body: some View {
        let saved = trial.preferences[screen.uuid]
        let rotates = state.canRotate && state.angle.map(DisplayAdjustment.angles.contains) == true
        let supportsHDR = state.canSetHDR && state.hdr != nil
        if rotates || supportsHDR || saved.protectsAppearance {
            Section {
                if rotates || saved.rotation != nil {
                    Toggle(isOn: binding(\.rotation) { current in
                        guard current.canRotate, let angle = current.angle, DisplayAdjustment.angles.contains(angle)
                        else { return nil }
                        return angle
                    }) {
                        LabeledContent("旋转角度", value: (saved.rotation ?? state.angle).map { "\($0)°" } ?? "未知")
                    }
                }
                if supportsHDR || saved.hdr != nil {
                    Toggle(isOn: binding(\.hdr) { $0.canSetHDR ? $0.hdr : nil }) {
                        LabeledContent("HDR 状态", value: (saved.hdr ?? state.hdr).map { $0 ? "开启" : "关闭" } ?? "未知")
                    }
                }
                if (saved.rotation != nil && !rotates) || (saved.hdr != nil && !supportsHDR) {
                    Text("当前无法设置的项目会跳过。仍可取消保护。").foregroundStyle(.secondary)
                }
                if let error { Text(error).foregroundStyle(.orange) }
            } header: {
                Label("画面保护", systemImage: "lock.display")
            } footer: {
                Text("勾选时记住当前值。重连、唤醒或屏幕配置变化后逐项试用恢复。15 秒内未确认会还原并停用该项。按住 ⌥ 启动可停用所有显示保护。")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .disabled(trial.pending)
        }
    }

    private func binding<Value>(_ key: WritableKeyPath<ModeProtection, Value?>,
                                read: @escaping (AdvancedCapabilities) -> Value?) -> Binding<Bool> {
        Binding(get: { trial.preferences[screen.uuid][keyPath: key] != nil }, set: { enabled in
            guard !trial.pending, !DisplayTrial.shared.busy else { return }
            error = nil
            var value: Value?
            if enabled {
                guard LayoutSession.shared.deadline == nil, ColorController.current?.trialID == nil,
                      ModeRecovery.canApply(screen, among: DisplayCatalog.screens(includeModes: false)),
                      let current = read(AdvancedDisplayAPI.snapshot(screen.id)),
                      DisplayCatalog.identity(screen.id) == screen.uuid else {
                    error = "无法核实当前画面。请先结束其他试用并重新检测。"
                    return
                }
                value = current
            }
            trial.objectWillChange.send()
            trial.preferences[screen.uuid][keyPath: key] = value
            update()
        })
    }
}
