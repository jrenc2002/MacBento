/**
 * [INPUT]: ActivitySession 按可见性驱动 SystemMeter 和 ProcessMeter。Darwin 提供本进程的记账内存。
 * [OUTPUT]: 比较首次使用前与指定轮数显示、隐藏后的内存。默认十轮。只输出汇总，不记录进程明细。
 * [POS]: 独立采样层基准。不创建窗口，不测 SwiftUI、排行排序或整个应用。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Darwin
import Foundation

@main
@MainActor
enum ActivityProbe {
    private enum Failure: String, Error {
        case cycles = "用法 / Usage  activity [1–600]"
        case footprint = "无法读取基准进程内存 / Cannot read probe footprint"
        case timeout = "未获取完整读数 / Sampling timed out"
        case hidden = "隐藏后仍有快照或趋势 / Frame or history retained while hidden"
    }

    private static func footprint() throws -> UInt64 {
        var usage = rusage_info_v0()
        let status = withUnsafeMutablePointer(to: &usage) {
            proc_pid_rusage(getpid(), RUSAGE_INFO_V0,
                            UnsafeMutableRawPointer($0).assumingMemoryBound(to: rusage_info_t?.self))
        }
        guard status == 0 else { throw Failure.footprint }
        return usage.ri_phys_footprint
    }

    private static func checkHidden(_ session: ActivitySession) throws {
        guard session.frame == nil, session.cpuHistory.isEmpty, session.memoryHistory.isEmpty else {
            throw Failure.hidden
        }
    }

    private static func measure() async throws {
        let args = CommandLine.arguments.dropFirst()
        guard args.count <= 1, let cycles = Int(args.first ?? "10"),
              (1...600).contains(cycles) else { throw Failure.cycles }
        let clock = ContinuousClock()
        var results: [(rows: Int, visible: UInt64, hidden: UInt64)] = []
        results.reserveCapacity(cycles)
        // 先触发计时和内存读取。所有格式化与打印留到最后。
        _ = try footprint()
        try await Task.sleep(for: .milliseconds(250))
        let before = try footprint()
        let session = ActivitySession()
        session.interval = 2
        defer { session.setVisible(false) }

        for _ in 0..<cycles {
            session.setVisible(true)
            let deadline = clock.now.advanced(by: .seconds(8))
            // 首帧只有 CPU 基线。等到两条趋势均有数据，不保留快照引用。
            while session.cpuHistory.isEmpty || session.memoryHistory.isEmpty ||
                    (session.frame?.processes.isEmpty ?? true) {
                guard clock.now < deadline else { throw Failure.timeout }
                try await Task.sleep(for: .milliseconds(50))
            }
            let rows = session.frame?.processes.count ?? 0
            let visible = try footprint()
            session.setVisible(false)
            try checkHidden(session)
            try await Task.sleep(for: .milliseconds(250))
            try checkHidden(session)
            results.append((rows, visible, try footprint()))
        }
        // 最后一次跨过正常刷新周期，检查已取消任务有没有回填快照。
        try await Task.sleep(for: .seconds(session.interval))
        try checkHidden(session)
        let settled = try footprint()

        func mib(_ bytes: UInt64) -> String { String(format: "%.3f", Double(bytes) / 1_048_576) }
        print("采样层记账内存 / Sampler physical footprint (MiB)")
        print("首次使用前 / Before first use", mib(before))
        print("轮 / Run | 进程数 / Rows | 显示 / Visible | 隐藏 250 ms / Hidden")
        for (index, row) in results.enumerated() {
            print(index + 1, row.rows, mib(row.visible), mib(row.hidden), separator: " | ")
        }
        print("末次隐藏并等待一个刷新周期 / After one extra hidden interval", mib(settled))
        print("所有隐藏检查通过 / All hidden-state checks passed")
    }

    static func main() async {
        do {
            try await measure()
        } catch {
            let message = (error as? Failure)?.rawValue ?? "测量中断 / Measurement interrupted"
            FileHandle.standardError.write(Data((message + "\n").utf8))
            exit(1)
        }
    }
}
