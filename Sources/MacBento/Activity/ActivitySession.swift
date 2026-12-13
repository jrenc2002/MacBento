/**
 * [INPUT]: 窗口可见性与刷新间隔决定读数时机。后台采样器串行读取整机和进程计数。
 * [OUTPUT]: ActivitySession 发布快照和整机趋势。ActivityFrame 标记采样时刻，定义趋势长度及 CPU、内存与磁盘读写排序。
 * [POS]: 活动监控页独占的会话。应用启动、菜单和工具搜索均不创建采样器。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Combine
import Foundation

struct ActivityFrame: Sendable {
    static let trendLimit = 30
    let system: SystemReading
    let processes: [ProcessReading]
    let sampledAt = ContinuousClock.now

    enum Order: String, CaseIterable {
        case cpu = "CPU", memory = "内存", read = "读出", write = "写入"

        // 速率缺测排在零之后。同速率按实际记账字节数和进程编号打破平局。
        func rate(_ row: ProcessReading) -> Double {
            switch self {
            case .cpu: row.cpu ?? -1
            case .memory: 0
            case .read: row.readPerSecond ?? -1
            case .write: row.writtenPerSecond ?? -1
            }
        }
    }

    func ranked(by order: Order, query: String) -> [ProcessReading] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let rows = term.isEmpty ? processes : processes.filter {
            $0.name.localizedCaseInsensitiveContains(term) || String($0.id) == term
        }
        return rows.sorted { a, b in
            let left = order.rate(a), right = order.rate(b)
            if left != right { return left > right }
            if a.footprint != b.footprint { return a.footprint > b.footprint }
            return a.id < b.id
        }
    }
}

protocol ActivitySampling: Actor {
    func read() -> ActivityFrame
}

private actor ActivitySampler: ActivitySampling {
    private var system = SystemMeter()
    private var processes = ProcessMeter()

    func read() -> ActivityFrame {
        ActivityFrame(system: system.sample(), processes: processes.sample())
    }
}

@MainActor
final class ActivitySession: ObservableObject {
    static let intervals = [2, 5, 10]
    @Published private(set) var frame: ActivityFrame?
    @Published var paused = false {
        didSet { if paused != oldValue { restart() } }
    }
    @Published var interval = 5 {
        didSet { if interval != oldValue { restart() } }
    }
    private(set) var cpuHistory: [Double] = []
    private(set) var memoryHistory: [Double] = []
    private let makeSampler: () -> any ActivitySampling
    private var task: Task<Void, Never>?
    private var visible = false

    init(makeSampler: @escaping () -> any ActivitySampling = { ActivitySampler() }) {
        self.makeSampler = makeSampler
    }

    deinit { task?.cancel() }

    func setVisible(_ value: Bool) {
        guard visible != value else { return }
        visible = value
        restart()
    }

    private func restart() {
        task?.cancel()
        task = nil
        if !visible {
            frame = nil
            cpuHistory = []
            memoryHistory = []
            return
        }
        guard !paused else { return }
        let seconds = Self.intervals.contains(interval) ? interval : 5
        let sampler = makeSampler()
        task = Task { [weak self] in
            while !Task.isCancelled {
                let latest = await sampler.read()
                guard !Task.isCancelled else { return }
                self?.receive(latest)
                do { try await Task.sleep(for: .seconds(seconds)) }
                catch { return }
            }
        }
    }

    private func receive(_ sample: ActivityFrame) {
        if let cpu = sample.system.cpu { Self.push(cpu / 100, into: &cpuHistory) }
        if let used = sample.system.memoryUsed, sample.system.memoryTotal > 0 {
            Self.push(Double(used) / Double(sample.system.memoryTotal), into: &memoryHistory)
        }
        frame = sample
    }

    static func push(_ value: Double, into series: inout [Double]) {
        if series.count == ActivityFrame.trendLimit { series.removeFirst() }
        series.append(min(1, max(0, value)))
    }
}
