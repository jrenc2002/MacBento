/**
 * [INPUT]: 设备类型决定初始切换点。用户可自定切换点和硬件下限。两路亮度取值均为 0...1。
 * [OUTPUT]: CombinedBrightness 在组合位置与硬件、软件亮度之间换算。非法请求或不同步的读数返回 nil。
 * [POS]: Hardware 的纯计算层。不访问设备。软件亮度交给 ColorController 解释，不推算实际尼特。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
struct CombinedBrightness: Codable, Equatable {
    var switchover: Double
    var minimum: Double

    init(apple: Bool) {
        self.init(switchover: apple ? 0.25 : 0.5)
    }

    init(switchover: Double, minimum: Double = 0) {
        self.switchover = switchover
        self.minimum = minimum
    }

    var isValid: Bool {
        (0.01...0.99).contains(switchover) && (0...0.99).contains(minimum)
    }

    // MARK: - 低段固定背光，高段撤去软件调暗。两段在切换点相接。
    func levels(at position: Double) -> (hardware: Double, software: Double)? {
        guard isValid, (0...1).contains(position) else { return nil }
        if position <= switchover {
            return (minimum, position / switchover)
        }
        let progress = (position - switchover) / (1 - switchover)
        return (minimum + (1 - minimum) * progress, 1)
    }

    // MARK: - 仅硬件读数允许半档误差。软件位置来自本地，不抹掉接近满值的微调。
    func position(hardware: Double, software: Double, tolerance: Double = 0.005) -> Double? {
        guard isValid, (0...1).contains(hardware), (0...1).contains(software),
              (0...0.5).contains(tolerance) else { return nil }
        // 百分比转浮点数后，恰好半档的差值会带入舍入误差。
        let allowed = tolerance == 0 ? 0 : tolerance + Double.ulpOfOne
        if software < 1 {
            guard abs(hardware - minimum) <= allowed else { return nil }
            return software * switchover
        }
        guard minimum - hardware <= allowed else { return nil }
        let progress = max(0, hardware - minimum) / (1 - minimum)
        return switchover + (1 - switchover) * progress
    }
}
