/**
 * [INPUT]: ScalingTarget 限定面板。ScalingDraft 提供本地草稿。ScalingInstallation 核对磁盘文件。
 * [OUTPUT]: ScalingEditor 缓存预览和校验结果。确认前冻结方案，确认后重新核对在线设备。
 * [POS]: 在主线程驱动原生面板。编辑只写偏好，授权成功后才记录实际应用的方案。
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
    @Published private(set) var plan: ScalingPlan
    @Published private(set) var baseline: ScalingPlan
    @Published private(set) var result: ScalingPlan.Result?
    @Published private(set) var guidance = ""
    @Published private(set) var canInstall = false
    @Published private(set) var busy = false
    @Published var request: Request?
    @Published var message: String?

    convenience init(target: ScalingTarget) {
        self.init(shelf: ScalingDraft(target: target), state: ScalingInstallation(model: target.model).read())
    }

    init(shelf: ScalingDraft, state: ScalingInstallation.State) {
        self.shelf = shelf
        target = shelf.target
        installation = ScalingInstallation(model: target.model)
        self.state = state
        (plan, baseline) = shelf.restore(state)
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
            } else if state == .conflict {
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
        guard !busy, removing ? state.installed : canInstall else { return }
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
        baseline = shelf.restore(state).baseline
        prepare()
    }
}
