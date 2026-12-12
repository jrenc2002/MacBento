/**
 * [INPUT]: 组合滑块位置、硬件上下限、切换点、重叠宽度和软件曲线。
 * [OUTPUT]: VolumeMapping 在组合位置与两路逻辑音量之间换算。gain 单独将软件位置变成振幅。
 * [POS]: Audio 的纯计算层。不访问硬件。两路读数偏离映射时返回 nil，保留用户手动调节。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct VolumeMapping: Codable, Equatable {
    var minimum: Double = 0.05
    var maximum: Double = 1
    var switchover: Double = 0.2
    var overlap: Double = 0
    var curve: Double = 2

    private func unit(_ value: Double) -> Double {
        value.isFinite ? min(1, max(0, value)) : 0
    }

    // MARK: - 重叠宽度在切换点两侧平分，超出滑块的部分截断。
    private var transition: (start: Double, end: Double) {
        let center = switchover.isFinite ? min(0.99, max(0.01, switchover)) : 0.2
        let half = min(0.98, unit(overlap)) / 2
        return (max(0, center - half), min(1, center + half))
    }

    private var ceiling: Double { unit(maximum) }
    private var floor: Double { min(unit(minimum), ceiling) }

    func levels(at position: Double) -> (hardware: Double, software: Double) {
        let x = unit(position)
        if x == 1 { return (ceiling, 1) }
        let (start, end) = transition
        let mix = max(0, x - start) / (1 - start)
        return (floor + (ceiling - floor) * mix, min(1, x / end))
    }

    func gain(at software: Double) -> Double {
        pow(unit(software), curve.isFinite ? min(5, max(1, curve)) : 2)
    }

    // MARK: - 两路在每一段都单调递增或保持不变。
    func position(hardware: Double, software: Double, tolerance: Double = 0.005) -> Double? {
        guard (0...1).contains(hardware), (0...1).contains(software),
              tolerance.isFinite, tolerance >= 0 else { return nil }
        let (start, end) = transition
        let allowed = tolerance + 8 * Double.ulpOfOne
        // 软件位置比硬件档位精确。优先保留它，防止硬件舍入把静音反推成非零。
        let exactSoftware = software * end
        if software < 1 && abs(levels(at: exactSoftware).hardware - hardware) <= allowed {
            return exactSoftware
        }
        if software == 0 { return nil }
        let slope = (ceiling - floor) / (1 - start)
        let delta = hardware - floor
        let candidate: Double
        // 两路误差之和为零时，较大的绝对误差最小。分别求三段直线的交点。
        if delta + software <= start / end {
            candidate = (delta + software) * end
        } else if slope > 0 && delta + (software - 1) >= (end - start) * slope {
            candidate = start + (delta + (software - 1)) / slope
        } else {
            candidate = start + (delta + software - start / end) / (slope + 1 / end)
        }
        let x = unit(candidate)
        let expected = levels(at: x)
        let error = max(abs(expected.hardware - hardware), abs(expected.software - software))
        return error <= allowed ? x : nil
    }
}
