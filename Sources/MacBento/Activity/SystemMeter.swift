/**
 * [INPUT]: Mach 提供整机 CPU 和内存计数。Darwin 提供交换空间、数据卷和网络接口的累计值。
 * [OUTPUT]: SystemMeter.sample() 返回一次 SystemReading。CPU 使用百分数，容量使用字节，网速使用字节每秒。
 * [POS]: Activity 的只读采样层。调用方控制生命周期。仅保留上次 CPU 与网卡计数，不启动定时器。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Darwin
import Foundation

struct SystemReading: Sendable {
    let cpu: Double?
    let memoryUsed: UInt64?
    let memoryTotal: UInt64
    let swapUsed: UInt64?
    let diskFree: UInt64?
    let diskTotal: UInt64?
    let receivedPerSecond: Double?
    let sentPerSecond: Double?
}

struct SystemMeter {
    private var lastTicks: Ticks?
    private var lastTraffic: Traffic?

    mutating func sample() -> SystemReading {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let ticks = Self.cpuTicks(host)
        let total = ProcessInfo.processInfo.physicalMemory
        let disk = Self.diskUsage()
        let traffic = Self.networkTraffic()
        let rate = traffic?.rate(after: lastTraffic)
        defer {
            lastTicks = ticks
            lastTraffic = traffic
        }
        return SystemReading(
            cpu: ticks?.percent(after: lastTicks),
            memoryUsed: Self.memoryUsage(host, total: total), memoryTotal: total,
            swapUsed: Self.swapUsage(), diskFree: disk?.free, diskTotal: disk?.total,
            receivedPerSecond: rate?.received, sentPerSecond: rate?.sent
        )
    }

    // MARK: - Mach 的四个全机累计计数均为 32 位。先逐项处理回绕，再以 64 位累加。
    struct Ticks {
        let user, system, idle, nice: UInt32

        func percent(after previous: Self?) -> Double? {
            guard let previous else { return nil }
            let busy = UInt64(user &- previous.user) + UInt64(system &- previous.system) + UInt64(nice &- previous.nice)
            let total = busy + UInt64(idle &- previous.idle)
            return total > 0 ? 100 * Double(busy) / Double(total) : nil
        }
    }

    private static func cpuTicks(_ host: host_t) -> Ticks? {
        var stats = host_cpu_load_info_data_t()
        let words = MemoryLayout.size(ofValue: stats) / MemoryLayout<integer_t>.size
        var count = mach_msg_type_number_t(words)
        let status = withUnsafeMutablePointer(to: &stats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: words) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard status == KERN_SUCCESS, count == words else { return nil }
        let t = stats.cpu_ticks
        return Ticks(user: t.0, system: t.1, idle: t.2, nice: t.3)
    }

    // MARK: - 用不可回收的匿名页近似应用内存。压缩只计实际占用页，不计换出页和文件缓存。
    static func usedBytes(_ stats: vm_statistics64_data_t, pageSize: UInt64, total: UInt64) -> UInt64? {
        guard stats.internal_page_count >= stats.purgeable_count, pageSize > 0 else { return nil }
        let app = UInt64(stats.internal_page_count - stats.purgeable_count)
        let used = app + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)
        guard used <= total / pageSize else { return nil }
        return used * pageSize
    }

    private static func memoryUsage(_ host: host_t, total: UInt64) -> UInt64? {
        var stats = vm_statistics64_data_t()
        let words = MemoryLayout.size(ofValue: stats) / MemoryLayout<integer_t>.size
        var count = mach_msg_type_number_t(words)
        let status = withUnsafeMutablePointer(to: &stats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: words) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        // 旧系统返回的结构较短。只要求覆盖到实际使用的最后一个字段。
        guard status == KERN_SUCCESS,
              let end = MemoryLayout<vm_statistics64_data_t>.offset(of: \.internal_page_count),
              Int(count) * MemoryLayout<integer_t>.size >= end + MemoryLayout<natural_t>.size else { return nil }
        return usedBytes(stats, pageSize: UInt64(getpagesize()), total: total)
    }

    private static func swapUsage() -> UInt64? {
        var usage = xsw_usage()
        var size = MemoryLayout.size(ofValue: usage)
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0,
              size == MemoryLayout.size(ofValue: usage) else { return nil }
        return usage.xsu_used
    }

    private static func diskUsage() -> (free: UInt64, total: UInt64)? {
        var disk = statfs()
        guard statfs("/System/Volumes/Data", &disk) == 0, disk.f_bsize > 0, disk.f_blocks > 0,
              disk.f_bavail <= disk.f_blocks, disk.f_blocks <= UInt64.max / UInt64(disk.f_bsize) else { return nil }
        return (disk.f_bavail * UInt64(disk.f_bsize), disk.f_blocks * UInt64(disk.f_bsize))
    }

    // MARK: - 只取启用且运行的 en 数字接口。跳过隧道、网桥和回环，避免重复统计同一流量。
    struct Traffic {
        struct Bytes {
            let received, sent: UInt64
        }

        let time: UInt64
        let links: [Int: Bytes]

        static func link(_ name: String, flags: UInt32) -> Int? {
            let required = UInt32(IFF_UP | IFF_RUNNING)
            guard flags & required == required, flags & UInt32(IFF_LOOPBACK | IFF_POINTOPOINT) == 0,
                  name.hasPrefix("en"), name.dropFirst(2).allSatisfy(\.isNumber) else { return nil }
            return Int(name.dropFirst(2))
        }

        func rate(after previous: Self?) -> (received: Double, sent: Double)? {
            guard let previous, time > previous.time, !links.isEmpty, links.count == previous.links.count else {
                return nil
            }
            var received = 0.0, sent = 0.0
            for (id, value) in links {
                guard let old = previous.links[id], value.received >= old.received, value.sent >= old.sent else {
                    return nil
                }
                received += Double(value.received - old.received)
                sent += Double(value.sent - old.sent)
            }
            let seconds = Double(time - previous.time) / 1e9
            return (received / seconds, sent / seconds)
        }
    }

    private static func networkTraffic() -> Traffic? {
        var mib: [Int32] = [CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFALLDATA, 0, IFDATA_GENERAL]
        let count = UInt32(mib.count)
        let stride = MemoryLayout<ifmibdata>.stride
        var size = 0
        guard sysctl(&mib, count, nil, &size, nil, 0) == 0, size > 0, size.isMultiple(of: stride) else { return nil }
        var data = [ifmibdata](repeating: ifmibdata(), count: size / stride)
        let status = data.withUnsafeMutableBytes { sysctl(&mib, count, $0.baseAddress, &size, nil, 0) }
        guard status == 0, size.isMultiple(of: stride), size / stride <= data.count else { return nil }
        var links = [Int: Traffic.Bytes]()
        for var device in data.prefix(size / stride) {
            let name = withUnsafeBytes(of: &device.ifmd_name) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            guard let id = Traffic.link(name, flags: device.ifmd_flags) else { continue }
            links[id] = Traffic.Bytes(received: device.ifmd_data.ifi_ibytes, sent: device.ifmd_data.ifi_obytes)
        }
        return Traffic(time: DispatchTime.now().uptimeNanoseconds, links: links)
    }
}
