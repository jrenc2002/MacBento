/**
 * [INPUT]: 详情页交付同一采样帧的进程行与时刻。ProcessIdentity 以编号和启动时刻区分进程。
 * [OUTPUT]: ProcessTrend 只保留当前进程的四项读数。按列计算最近 30 帧峰值，保留独立缺口。
 * [POS]: Activity 详情页独占历史。无采样器，不持有名称、整帧或其他进程。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct ProcessTrend {
    struct Point {
        let cpu: Double?
        let memory: UInt64
        let read: Double?
        let write: Double?

        func value(_ metric: ActivityFrame.Order) -> Double? {
            switch metric {
            case .cpu: cpu
            case .memory: Double(memory)
            case .read: read
            case .write: write
            }
        }
    }

    private var identity: ProcessIdentity?
    private var latest: ContinuousClock.Instant?
    private(set) var points: [Point] = []

    func matches(_ row: ProcessReading) -> Bool {
        identity == ProcessIdentity(row)
    }

    mutating func record(_ row: ProcessReading, at instant: ContinuousClock.Instant, paused: Bool) {
        if !matches(row) { clear() }
        guard !paused, row.id > 0, row.started > 0 else { return }
        if let latest, instant <= latest { return }
        identity = ProcessIdentity(row)
        latest = instant
        if points.count == ActivityFrame.trendLimit { points.removeFirst() }
        points.append(Point(cpu: row.cpu, memory: row.footprint, read: row.readPerSecond, write: row.writtenPerSecond))
    }

    func peak(_ metric: ActivityFrame.Order) -> Double? {
        points.lazy.compactMap { $0.value(metric) }.max()
    }

    mutating func clear() { self = Self() }
}
