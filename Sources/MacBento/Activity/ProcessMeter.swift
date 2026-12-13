/**
 * [INPUT]: Darwin 提供进程编号、短名称和资源计数。后台采样器决定何时读取。
 * [OUTPUT]: ProcessMeter.sample 返回可读进程的启动时刻、名称、CPU 百分比、记账内存和磁盘每秒读写字节数。
 * [POS]: Activity 的只读进程边界。排行复用计数表去重，详情可按需复核启动时刻。根据上轮缺测数预留空间，按本轮可读数缩容，不读取路径或文件内容。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Darwin

struct ProcessReading: Identifiable, Sendable {
    // 两个缺测标记放在 CPU 与编号间的空隙内。只有对应读数存在时才返回存储值。
    let name: String
    let cpu: Double?
    private let hasReadRate: Bool
    private let hasWriteRate: Bool
    let id: Int32
    let footprint: UInt64
    let started: UInt64
    private let readRate: Double
    private let writeRate: Double
    var readPerSecond: Double? { hasReadRate ? readRate : nil }
    var writtenPerSecond: Double? { hasWriteRate ? writeRate : nil }

    init(id: Int32, name: String, cpu: Double?, footprint: UInt64, readPerSecond: Double? = nil,
         writtenPerSecond: Double? = nil, started: UInt64 = 0) {
        self.id = id
        self.name = name
        self.cpu = cpu
        self.footprint = footprint
        hasReadRate = readPerSecond != nil
        hasWriteRate = writtenPerSecond != nil
        readRate = readPerSecond ?? 0
        writeRate = writtenPerSecond ?? 0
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
        fileprivate var generation = false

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

    private var generation = false
    // 非负 pid_t 的个数能放入 UInt32。复用标记后的空隙，采样器仍占 16 字节。
    private var unreadableCount: UInt32 = 0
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
            unreadableCount = 0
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
        // 每轮结束只保留本轮成功的计数，所以两种交替标记足以区分新旧。
        generation.toggle()
        // 沿用上轮的缺测数。新增编号先按可读预留，减少数量回升时逐级扩容。
        // 估算只影响容量。成功项复用计数表去重，失败项单独记住。
        let expected = min(ids.count, max(previous.count, ids.count - Int(unreadableCount)))
        var failed = Set<pid_t>(minimumCapacity: ids.count - expected)
        previous.reserveCapacity(expected)
        var rows: [ProcessReading] = []
        rows.reserveCapacity(expected)
        for id in ids where id >= 0 {
            let index = previous.index(forKey: id)
            let old = index.map { previous.values[$0] }
            guard old?.generation != generation, old != nil || !failed.contains(id) else { continue }
            guard let (name, value, footprint) = read(id) else {
                if let index { previous.remove(at: index) }
                failed.insert(id)
                continue
            }
            var counters = value
            counters.generation = generation
            if let index {
                previous.values[index] = counters
            } else {
                // 满表才检查整批退出，先腾出位置，避免新旧两批同时扩容。
                if previous.count == previous.capacity, previous.count > rows.count {
                    let online = Set(ids)
                    // 本轮成功的行不会退出，其余编号给出删除数量上限。
                    var removed: [pid_t] = []
                    removed.reserveCapacity(previous.count - rows.count)
                    for key in previous.keys where !online.contains(key) { removed.append(key) }
                    for key in removed { previous.removeValue(forKey: key) }
                }
                previous[id] = counters
            }
            let disk = counters.diskRates(since: old, secondsPerTick: secondsPerTick)
            rows.append(ProcessReading(id: id, name: name, cpu: counters.percent(since: old), footprint: footprint,
                                       readPerSecond: disk.read, writtenPerSecond: disk.written, started: counters.started))
        }
        // 按读到的进程数缩容。总数一致时，本轮已覆盖整张表，无须遍历。
        if previous.capacity > 2 * rows.count {
            // 全部仍可读时 filter 会保留旧容量。按实测数量建表才会释放多余空间。
            var retained = [pid_t: Counters](minimumCapacity: rows.count)
            for (id, value) in previous where value.generation == generation { retained[id] = value }
            previous = retained
        } else if previous.count != rows.count {
            let removed = previous.compactMap { $0.value.generation != generation ? $0.key : nil }
            for id in removed { previous.removeValue(forKey: id) }
        }
        unreadableCount = UInt32(failed.count)
        return rows
    }
}
