/**
 * [INPUT]: Darwin 提供进程编号、短名称和资源计数。后台采样器决定何时读取。
 * [OUTPUT]: ProcessMeter.sample 返回可读进程的名称、CPU 百分比和内核记账内存字节数。
 * [POS]: Activity 的只读进程边界。只保留上一轮的 CPU 计数器，不读取参数、路径或窗口标题。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Darwin

struct ProcessReading: Identifiable, Sendable {
    let id: Int32
    let name: String
    let cpu: Double?
    let footprint: UInt64
}

struct ProcessMeter {
    struct Counters {
        let started: UInt64
        let sampled: UInt64
        let user: UInt64
        let system: UInt64

        // 两端使用同一种 Mach 时钟单位。一个满载逻辑核心为 100%。
        func percent(since old: Self?) -> Double? {
            guard let old, started == old.started, sampled > old.sampled,
                  user >= old.user, system >= old.system else { return nil }
            let active = Double(user - old.user) + Double(system - old.system)
            return 100 * active / Double(sampled - old.sampled)
        }
    }

    private var previous: [pid_t: Counters] = [:]

    mutating func sample() -> [ProcessReading] {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else {
            previous.removeAll()
            return []
        }
        // 为两次调用间启动的进程留出余量。只遍历系统实际返回的编号。
        var ids = [pid_t](repeating: 0, count: Int(estimate) + 128)
        let count = ids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
        var buffer = [UInt8](repeating: 0, count: 2 * Int(MAXCOMLEN) + 1)
        return sample(ids.prefix(max(0, Int(count)))) { pid in
            var usage = rusage_info_v0()
            let status = withUnsafeMutablePointer(to: &usage) {
                proc_pid_rusage(pid, RUSAGE_INFO_V0,
                                UnsafeMutableRawPointer($0).assumingMemoryBound(to: rusage_info_t?.self))
            }
            guard status == 0, usage.ri_proc_exit_abstime == 0 else { return nil }
            let counters = Counters(started: usage.ri_proc_start_abstime, sampled: mach_absolute_time(),
                                    user: usage.ri_user_time, system: usage.ri_system_time)
            let length = buffer.withUnsafeMutableBytes { proc_name(pid, $0.baseAddress, UInt32($0.count)) }
            let name = length > 0 ? String(decoding: buffer.prefix(Int(length)), as: UTF8.self) : "PID \(pid)"
            return (name, counters, usage.ri_phys_footprint)
        }
    }

    // MARK: - 未读到的进程不沿用旧值。下一轮重现时先建立新基线。
    mutating func sample(_ ids: ArraySlice<pid_t>,
                         read: (pid_t) -> (String, Counters, UInt64)?) -> [ProcessReading] {
        var next = [pid_t: Counters](minimumCapacity: ids.count)
        var rows: [ProcessReading] = []
        rows.reserveCapacity(ids.count)
        for id in ids where id >= 0 && next[id] == nil {
            guard let (name, counters, footprint) = read(id) else { continue }
            let cpu = counters.percent(since: previous[id])
            rows.append(ProcessReading(id: id, name: name, cpu: cpu, footprint: footprint))
            next[id] = counters
        }
        previous = next
        return rows
    }
}
