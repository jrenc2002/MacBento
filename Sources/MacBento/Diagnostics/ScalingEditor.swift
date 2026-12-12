/**
 * [INPUT]: ScalingTarget 限定面板。ScalingDraft 存储草稿。ScalingAudit 对照磁盘文件与系统模式。
 * [OUTPUT]: ScalingEditor 分别发布已安装的核验结果与待应用的预览。文件变化后废止旧确认。
 * [POS]: 面板刷新不改草稿。用户确认后重新定位设备，只有授权写入通过复核才登记应用记录。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
final class ScalingEditor: ObservableObject {
    struct Request: Identifiable {
        let id = UUID()
        let change: ScalingInstallation.Change
        let plan: ScalingPlan?
        let count: Int
    }

    let target: ScalingTarget
    private let shelf: ScalingDraft
    private let installation: ScalingInstallation
    @Published private(set) var state: ScalingInstallation.State
    @Published private(set) var available: ScalingAvailability
    @Published private(set) var audit: ScalingAudit?
    @Published private(set) var plan: ScalingPlan
    @Published private(set) var baseline: ScalingPlan
    @Published private(set) var result: ScalingPlan.Result?
    @Published private(set) var guidance = ""
    @Published private(set) var canInstall = false
    @Published private(set) var busy = false
    @Published var request: Request?
    @Published var message: String?

    convenience init(target: ScalingTarget, modes: [DisplayMode]) {
        self.init(shelf: ScalingDraft(target: target), state: ScalingInstallation(model: target.model).read(),
                  modes: modes)
    }

    init(shelf: ScalingDraft, state: ScalingInstallation.State, modes: [DisplayMode] = []) {
        self.shelf = shelf
        target = shelf.target
        installation = ScalingInstallation(model: target.model)
        self.state = state
        available = ScalingAvailability(modes: modes, rotated: shelf.target.rotated)
        (plan, baseline) = shelf.restore(state)
        audit = ScalingAudit(model: target.model, state: state, available: available)
        prepare()
    }

    var canRemove: Bool { state.installed && audit?.readOnly == false }

    // MARK: - 模式刷新与草稿编辑分开。外部替换文件后须重新确认。
    func refresh(modes: [DisplayMode]) {
        refresh(state: installation.read(), modes: modes)
    }

    func refresh(state latest: ScalingInstallation.State, modes: [DisplayMode]) {
        guard !busy else { return }
        available = ScalingAvailability(modes: modes, rotated: target.rotated)
        if latest != state {
            request = nil
            message = "系统配置已变化。已保留草稿，请重新核对。"
            baseline = shelf.restore(latest).baseline
        }
        state = latest
        audit = ScalingAudit(model: target.model, state: latest, available: available)
        prepare()
    }

    var editing: Binding<ScalingPlan> {
        Binding(get: { self.plan }, set: { self.edit($0) })
    }

    func edit(_ draft: ScalingPlan?) {
        plan = draft ?? baseline
        shelf.save(draft)
        message = nil
        prepare()
    }

    private func prepare() {
        result = nil
        canInstall = false
        do {
            let prepared = try plan.prepare(for: target.model, native: target.native)
            result = prepared
            let incomplete = plan.custom.filter { $0.size == nil }.count
            if incomplete > 0 {
                guidance = "已跳过 \(incomplete) 行无效尺寸。请补全或删除后再应用。"
            } else if state == .conflict || (state.installed && !canRemove) {
                guidance = "已有其他配置，或文件已修改。仍可预览和导出。"
            } else if state.installed, try installation.state(for: prepared) == state {
                guidance = "与已安装的配置相同。"
            } else {
                guidance = prepared.sizes.isEmpty ? "此配置只设置显示名称。" : "更改只保存在草稿中。"
                canInstall = true
            }
        } catch DisplayOverride.Issue.missingContent {
            guidance = "开启自动生成、添加自定尺寸或填写显示名称。"
        } catch {
            guidance = error.localizedDescription
        }
    }

    func confirm(removing: Bool) {
        guard !busy, removing ? canRemove : canInstall else { return }
        let desired = removing ? nil : result
        do {
            let change = try installation.change(from: state, to: desired)
            request = Request(change: change, plan: removing ? nil : plan, count: desired?.sizes.count ?? 0)
        } catch { message = error.localizedDescription }
    }

    func apply(_ confirmed: Request, display: DisplayInfo) async {
        guard !busy else { return }
        let screens = DisplayCatalog.screens(includeModes: false)
        guard ScalingTarget.inspect(display, screens: screens) == target else {
            message = "屏幕连接已改变。请刷新后重新确认。"
            return
        }
        busy = true
        defer { busy = false }
        do {
            try await installation.apply(confirmed.change)
            shelf.recordApplied(confirmed.plan)
            message = confirmed.plan == nil ? "已移除配置。请重启 Mac 后核对。" : "已写入配置。请重启 Mac 后核对可用模式。"
        } catch { message = error.localizedDescription }
        state = installation.read()
        audit = ScalingAudit(model: target.model, state: state, available: available)
        baseline = shelf.restore(state).baseline
        prepare()
    }
}
