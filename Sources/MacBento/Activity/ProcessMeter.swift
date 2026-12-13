/**
 * [INPUT]: Darwin 提供进程编号、短名称和资源计数。后台采样器决定何时读取。
 * [OUTPUT]: ProcessMeter.sample 返回可读进程的启动时刻、名称、CPU 百分比、记账内存和磁盘每秒读写字节数。
 * [POS]: Activity 的只读进程边界。排行每轮每个编号只读一次，详情可按需复核启动时刻，共用 CPU 与磁盘基线，批量退出后缩小计数表，不读取路径或文件内容。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Darwin

struct ProcessReading: Identifiable, Sendable {
    // 编号放入可选百分比后的对齐空隙。增加启动时刻后，数组每行仍占相同字节数。
    let name: String
    let cpu: Double?
    let id: Int32
    let footprint: UInt64
    let started: UInt64
    var readPerSecond: Double?
    var writtenPerSecond: Double?

    init(id: Int32, name: String, cpu: Double?, footprint: UInt64, readPerSecond: Double? = nil,
         writtenPerSecond: Double? = nil, started: UInt64 = 0) {
        self.id = id
        self.name = name
        self.cpu = cpu
        self.footprint = footprint
        self.readPerSecond = readPerSecond
        self.writtenPerSecond = writtenPerSecond
        self.started = started
    }
}

struct ProcessMeter {
    struct Counters {
        let started: UInt64
        let sampled: UInt64
        let user: UInt64
        let system: UInt64
        var readBytes: UInt64?
        var writtenBytes: UInt64?

        // 两端使用同一种 Mach 时钟单位。一个满载逻辑核心为 100%。
        func percent(since old: Self?) -> Double? {
            guard let old, started == old.started, sampled > old.sampled,
                  user >= old.user, system >= old.system else { return nil }
            let active = Double(user - old.user) + Double(system - old.system)
            return 100 * active / Double(sampled - old.sampled)
        }

        // 字节计数按方向单独校验。先做整数差，再按实际间隔换算，避免大累计值丢失低位。
        func diskRates(since old: Self?, secondsPerTick: Double?) -> (read: Double?, written: Double?) {
            guard let old, started == old.started, sampled > old.sampled,
                  let secondsPerTick else { return (nil, nil) }
            let seconds = Double(sampled - old.sampled) * secondsPerTick
            guard seconds.isFinite, seconds > 0 else { return (nil, nil) }
            func rate(_ current: UInt64?, _ previous: UInt64?) -> Double? {
                guard let current, let previous, current >= previous else { return nil }
                let value = Double(current - previous) / seconds
                return value < Double(Int64.max) ? value : nil
            }
            return (rate(readBytes, old.readBytes), rate(writtenBytes, old.writtenBytes))
        }
    }

    private var previous: [pid_t: Counters] = [:]
    private static let secondsPerTick: Double? = {
        var base = mach_timebase_info_data_t()
        guard mach_timebase_info(&base) == KERN_SUCCESS, base.numer > 0, base.denom > 0 else { return nil }
        return Double(base.numer) / Double(base.denom) / 1e9
    }()

    static func usage(_ pid: pid_t) -> rusage_info_v2? {
        var usage = rusage_info_v2()
        let status = withUnsafeMutablePointer(to: &usage) {
            proc_pid_rusage(pid, RUSAGE_INFO_V2,
                            UnsafeMutableRawPointer($0).assumingMemoryBound(to: rusage_info_t?.self))
        }
        guard status == 0, usage.ri_proc_exit_abstime == 0 else { return nil }
        return usage
    }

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
            guard let usage = Self.usage(pid) else { return nil }
            let counters = Counters(started: usage.ri_proc_start_abstime, sampled: mach_absolute_time(),
                                    user: usage.ri_user_time, system: usage.ri_system_time,
                                    readBytes: usage.ri_diskio_bytesread, writtenBytes: usage.ri_diskio_byteswritten)
            let length = buffer.withUnsafeMutableBytes { proc_name(pid, $0.baseAddress, UInt32($0.count)) }
            let name = length > 0 ? String(decoding: buffer.prefix(Int(length)), as: UTF8.self) : "PID \(pid)"
            return (name, counters, usage.ri_phys_footprint)
        }
    }

    // MARK: - 未读到的进程不沿用旧值。下一轮重现时先建立新基线。
    mutating func sample(_ ids: ArraySlice<pid_t>, secondsPerTick: Double? = ProcessMeter.secondsPerTick,
                         read: (pid_t) -> (String, Counters, UInt64)?) -> [ProcessReading] {
        // 先移除已退出的进程，避免新旧两批同时占用计数表。留出一倍余量吸收短时波动。
        var pending = Set(ids)
        if previous.capacity > 2 * ids.count {
            previous = previous.filter { pending.contains($0.key) }
        } else {
            let removed = previous.keys.filter { !pending.contains($0) }
            for id in removed { previous.removeValue(forKey: id) }
        }
        previous.reserveCapacity(ids.count)
        var rows: [ProcessReading] = []
        rows.reserveCapacity(ids.count)
        // 保留系统顺序。无论读数成功与否，同一轮各编号只尝试一次。
        for id in ids where id >= 0 && pending.remove(id) != nil {
            guard let (name, counters, footprint) = read(id) else {
                previous.removeValue(forKey: id)
                continue
            }
            let old = previous.updateValue(counters, forKey: id)
            let disk = counters.diskRates(since: old, secondsPerTick: secondsPerTick)
            rows.append(ProcessReading(id: id, name: name, cpu: counters.percent(since: old), footprint: footprint,
                                       readPerSecond: disk.read, writtenPerSecond: disk.written, started: counters.started))
        }
        return rows
    }
}
