/**
 * [INPUT]: ScalingTarget 提供型号和面板尺寸。ScalingInstallation.State 提供磁盘实况。
 * [OUTPUT]: ScalingDraft 按型号存储编辑内容。仅当上次应用的方案能重建磁盘文件时才用它撤销编辑。
 * [POS]: 缩放面板的本地偏好。草稿与安装记录分键保存，延迟返回的授权不会覆盖后续编辑。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct ScalingDraft {
    let target: ScalingTarget
    var defaults = UserDefaults.standard

    private var key: String {
        "scaling.v1.\(target.model.vendor).\(target.model.product)"
    }

    private func load(_ suffix: String) -> ScalingPlan? {
        guard let data = defaults.data(forKey: key + suffix) else { return nil }
        return try? JSONDecoder().decode(ScalingPlan.self, from: data)
    }

    private func write(_ plan: ScalingPlan?, suffix: String) {
        guard let plan else { return defaults.removeObject(forKey: key + suffix) }
        if let data = try? JSONEncoder().encode(plan) { defaults.set(data, forKey: key + suffix) }
    }

    func save(_ plan: ScalingPlan?) { write(plan, suffix: ".draft") }
    func recordApplied(_ plan: ScalingPlan?) { write(plan, suffix: ".applied") }

    func restore(_ state: ScalingInstallation.State) -> (draft: ScalingPlan, baseline: ScalingPlan) {
        let baseline = matchingPlan(state) ?? ScalingPlan()
        return (load(".draft") ?? baseline, baseline)
    }

    private func matchingPlan(_ state: ScalingInstallation.State) -> ScalingPlan? {
        guard state.installed, let plan = load(".applied"),
              let result = try? plan.prepare(for: target.model, native: target.native) else { return nil }
        let installation = ScalingInstallation(model: target.model)
        return (try? installation.state(for: result)) == state ? plan : nil
    }
}
