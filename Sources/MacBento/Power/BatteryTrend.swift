/**
 * [INPUT]: 电池页展开时提供同次读取的电量与 BatteryDetail。连续时钟标记实际取样时间。
 * [OUTPUT]: BatteryTrend 保留最近十分钟的电量和有方向的电池功率。BatteryTrendSession 独占采样任务，停止即清空。
 * [POS]: Power 可见页的临时历史。只保留绘图值，独立于电量提醒，不向磁盘写入。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Combine

struct BatteryTrend {
    static let interval = Duration.seconds(10)
    private static let window = Duration.seconds(600)

    struct Point {
        let at: ContinuousClock.Instant
        let percent: Double?
        let watts: Double?

        init(percent: Int?, detail: BatteryDetail?, at: ContinuousClock.Instant = .now) {
            self.at = at
            self.percent = percent.map(Double.init)
            // 驱动解码已核对供电方向。缺少电压或电流时保留空值。
            watts = detail?.estimatedWatts.map { detail?.flow == .discharging ? -$0 : $0 }
        }
    }

    private(set) var points: [Point] = []
    var span: Duration {
        guard let first = points.first, let last = points.last else { return .zero }
        return last.at - first.at
    }

    mutating func append(_ point: Point) {
        if let last = points.last, point.at - last.at < Self.interval { return }
        points.removeAll { point.at - $0.at > Self.window }
        points.append(point)
    }

    // MARK: - 分别在缺测和错过采样周期处断开。休眠后不补点。
    func segments(_ key: KeyPath<Point, Double?>) -> [[Point]] {
        var result: [[Point]] = []
        var previous: ContinuousClock.Instant?
        for point in points {
            guard point[keyPath: key] != nil else { previous = nil; continue }
            if let previous, point.at - previous < Self.interval * 2 {
                result[result.count - 1].append(point)
            } else {
                result.append([point])
            }
            previous = point.at
        }
        return result
    }
}

// MARK: - 每次展开重新取第一帧。收起、窗口隐藏或电池消失时放弃本次历史。
@MainActor
final class BatteryTrendSession: ObservableObject {
    @Published private(set) var history: BatteryTrend?
    private var task: Task<Void, Never>?

    deinit { task?.cancel() }

    func start(read: @escaping () -> BatteryTrend.Point?) {
        guard task == nil, let first = read() else { return }
        var initial = BatteryTrend()
        initial.append(first)
        history = initial
        task = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: BatteryTrend.interval, tolerance: .seconds(1)) }
                catch { return }
                guard !Task.isCancelled, let self else { return }
                guard let point = read() else { self.stop(); return }
                self.history?.append(point)
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        if history != nil { history = nil }
    }
}
