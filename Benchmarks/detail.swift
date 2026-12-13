/**
 * [INPUT]: ProcessMeter 读取本进程和一名测试子进程。ProcessDetail 通过系统调用复核身份与父子关系。
 * [OUTPUT]: 报告一万次按需读取前后四个时点的本进程记账内存。只输出汇总，不记录进程号或名称。
 * [POS]: 独立验证活动监控的详情读取。只给出两行测试记录，不启动列表采样或界面。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Darwin
import Foundation

@main
enum DetailProbe {
    private enum Failure: Error { case counters, family, stale }

    private static func row(_ pid: pid_t, name: String) throws -> ProcessReading {
        guard let usage = ProcessMeter.usage(pid) else { throw Failure.counters }
        return ProcessReading(id: pid, name: name, cpu: nil, footprint: usage.ri_phys_footprint,
                              started: usage.ri_proc_start_abstime)
    }

    private static func footprint() throws -> UInt64 {
        guard let value = ProcessMeter.usage(getpid()) else { throw Failure.counters }
        return value.ri_phys_footprint
    }

    private static func measure() async throws {
        // 管道没有输入，子进程等待 EOF。无论校验成败，都关闭写端并回收子进程。
        let input = Pipe()
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/cat")
        child.standardInput = input
        child.standardOutput = FileHandle.nullDevice
        try child.run()
        defer {
            input.fileHandleForWriting.closeFile()
            child.waitUntilExit()
        }
        let parent = try row(getpid(), name: "parent")
        let worker = try row(child.processIdentifier, name: "worker")
        let rows = [parent, worker]
        let counts = [0, 100, 1_000, 10_000]
        var readings = [UInt64]()
        readings.reserveCapacity(counts.count)
        var completed = 0
        for limit in counts {
            while completed < limit {
                guard let detail = await ProcessDetail.sample(parent, rows: rows),
                      detail.parent == getppid(), detail.children?.contains(worker.id) == true,
                      detail.names[worker.id] == worker.name, (detail.threads ?? 0) > 0,
                      detail.uptime != nil else { throw Failure.family }
                completed += 1
            }
            readings.append(try footprint())
        }
        guard let reverse = await ProcessDetail.sample(worker, rows: rows),
              reverse.parent == parent.id, reverse.names[parent.id] == parent.name else { throw Failure.family }
        let stale = ProcessReading(id: worker.id, name: worker.name, cpu: nil, footprint: 0,
                                   started: worker.started &+ 1)
        guard await ProcessDetail.sample(stale, rows: rows) == nil else { throw Failure.stale }
        print("读取次数 / Calls | 记账内存 / Footprint (MiB)")
        for (calls, bytes) in zip(counts, readings) {
            print(calls, String(format: "%.3f", Double(bytes) / 1_048_576), separator: " | ")
        }
        print("父子关系、线程和启动时刻校验通过 / Family, thread and identity checks passed")
    }

    static func main() async {
        do { try await measure() }
        catch {
            FileHandle.standardError.write(Data("详情测量中断 / Detail probe failed (\(error))\n".utf8))
            exit(1)
        }
    }
}
