/**
 * [INPUT]: 以两组固定编号向 ProcessMeter 注入模拟读数。Darwin 仅读取本进程的记账内存。
 * [OUTPUT]: 报告每帧耗时、每行字节数、抽样内存增量、总行数与校验和。输入错误或读数缺失时退出。
 * [POS]: 独立编入两版采样代码。隔离系统调用耗时，补充 activity.swift 的真实进程开关测量。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Darwin
import Foundation

@main
enum ProcessProbe {
    private enum Scenario: String {
        case stable, missing, churn, replace, spike

        func alternate(_ ids: [pid_t]) -> [pid_t] {
            switch self {
            case .stable, .missing: return ids
            case .churn: return ids.enumerated().map { $1 + ($0 % 50 == 0 ? 1 : 0) }
            case .replace: return ids.map { $0 + 1 }
            case .spike: return Array(ids.prefix(ids.count / 5))
            }
        }
    }

    private static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(1)
    }

    private static func footprint() -> Int {
        guard let value = ProcessMeter.usage(getpid())?.ri_phys_footprint else {
            fail("无法读取基准进程内存 / Cannot read probe footprint")
        }
        return Int(value)
    }

    static func main() {
        let arguments = CommandLine.arguments
        guard arguments.count == 2, let scenario = Scenario(rawValue: arguments[1]) else {
            fail("用法 / Usage  process stable|missing|churn|replace|spike")
        }
        let rounds = 3_000
        let ids = (0..<760).map { pid_t($0 * 103) }
        let inputs = [ids, scenario.alternate(ids)]
        let missing = scenario == .missing
        var meter = ProcessMeter()
        var snapshot: [ProcessReading] = []
        var total = 0
        var checksum = 0.0
        let initial = footprint()
        var largest = initial
        let start = DispatchTime.now()
        for i in 0..<rounds {
            let frame = inputs[i % 2]
            let rows = meter.sample(frame[...], secondsPerTick: 0.001) { id in
                guard !missing || id % 4 != 0 else { return nil }
                let tick = UInt64(i)
                let counts = ProcessMeter.Counters(started: UInt64(id), sampled: 38 + tick,
                                                   user: 2 * tick, system: 4 * tick,
                                                   readBytes: 2 * tick, writtenBytes: 4 * tick)
                return ("test", counts, tick)
            }
            total += rows.count
            // 上一帧保留到新帧可用。交替抽查 CPU 和读盘，缺测与零分开计数。
            if !snapshot.isEmpty {
                checksum += snapshot[i * 89 % snapshot.count].readPerSecond ?? -1
                checksum += snapshot[i * 53 % snapshot.count].cpu ?? -1
            }
            snapshot = rows
            if i < 10 || i % 200 == 0 { largest = max(largest, footprint()) }
        }
        let elapsed = DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds
        let final = footprint()
        let average = Double(elapsed) / Double(rounds) / 1_000
        print(scenario.rawValue, total, Int(checksum), MemoryLayout<ProcessReading>.stride,
              String(format: "%.2f", average), max(largest, final) - initial, final - initial)
    }
}
