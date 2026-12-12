#!/usr/bin/env swift
/**
 * [INPUT]: Darwin 提供进程路径、资源累计量和单调时钟。MACBENTO_APP 与 MACBENTO_BASELINE 可指定两个程序包。
 * [OUTPUT]: 对两个主进程按相同间隔采样，输出中英双语 Markdown 表格。
 * [POS]: 独立验收工具。只读系统计数器，不向应用注入计时代码。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Darwin
import Foundation

func executable(_ variable: String) -> String? {
    ProcessInfo.processInfo.environment[variable].map {
        URL(fileURLWithPath: $0).appendingPathComponent("Contents/MacOS/MacBento")
            .resolvingSymlinksInPath().path
    }
}
let selectedPath = executable("MACBENTO_APP")
let baselinePath = executable("MACBENTO_BASELINE")
let names = ["MacBento", baselinePath == nil ? "BetterDisplay" : "MacBento baseline"]

// MARK: - 按可执行文件名全匹配，排除名称前缀相同的辅助进程。

func findProcesses() -> [String: [pid_t]] {
    let hint = proc_listallpids(nil, 0)
    guard hint > 0 else { return [:] }
    var pids = [pid_t](repeating: 0, count: Int(hint) + 128)
    let count = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
    var path = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
    var matches: [String: [pid_t]] = [:]
    for pid in pids.prefix(max(0, Int(count))) {
        let length = path.withUnsafeMutableBytes { proc_pidpath(pid, $0.baseAddress, UInt32($0.count)) }
        guard length > 0, let name = String(cString: path).split(separator: "/").last else { continue }
        if name == "MacBento" {
            let executable = URL(fileURLWithPath: String(cString: path)).resolvingSymlinksInPath()
            if executable.path == baselinePath {
                matches[names[1], default: []].append(pid)
            } else if selectedPath == nil || executable.path == selectedPath {
                matches[names[0], default: []].append(pid)
            }
        } else if baselinePath == nil && name == "BetterDisplay" {
            matches[names[1], default: []].append(pid)
        }
    }
    return matches
}

struct Sample {
    let ticks: UInt64
    let usage: rusage_info_v2

    init?(_ pid: pid_t) {
        var info = rusage_info_v2()
        let status = withUnsafeMutablePointer(to: &info) { ptr in
            proc_pid_rusage(pid, RUSAGE_INFO_V2,
                            UnsafeMutableRawPointer(ptr).assumingMemoryBound(to: rusage_info_t?.self))
        }
        guard status == 0, info.ri_proc_exit_abstime == 0 else { return nil }
        ticks = mach_absolute_time()
        usage = info
    }
}

// MARK: - 每台设备的 Mach 时基不同。CPU 分子和分母都以原始时钟刻度计。

func metrics(_ samples: [Sample]) -> [String]? {
    guard let first = samples.first, let last = samples.last, last.ticks > first.ticks,
          first.usage.ri_proc_start_abstime == last.usage.ri_proc_start_abstime else { return nil }
    let ticks = Double(last.ticks - first.ticks)
    var base = mach_timebase_info_data_t()
    mach_timebase_info(&base)
    let seconds = ticks * Double(base.numer) / Double(base.denom) / 1e9
    let mib = 1_048_576.0
    func delta(_ key: KeyPath<rusage_info_v2, UInt64>) -> Double {
        Double(last.usage[keyPath: key]) - Double(first.usage[keyPath: key])
    }
    func number(_ value: Double) -> String { String(format: "%.3f", value) }
    func memory(_ key: KeyPath<rusage_info_v2, UInt64>) -> [String] {
        let values = samples.map { Double($0.usage[keyPath: key]) / mib }
        return [number(values.reduce(0, +) / Double(values.count)), number(values.max() ?? 0)]
    }
    let cpu = delta(\.ri_user_time) + delta(\.ri_system_time)
    return [number(seconds), number(100 * cpu / ticks)]
        + memory(\.ri_resident_size) + memory(\.ri_phys_footprint)
        + [number(delta(\.ri_interrupt_wkups) / seconds),
           number(delta(\.ri_pkg_idle_wkups) / seconds),
           number(delta(\.ri_diskio_bytesread) / mib),
           number(delta(\.ri_diskio_byteswritten) / mib)]
}

let labels = [
    "经过时间 / Elapsed (s)", "平均 CPU / Mean CPU (%)",
    "平均驻留内存 / Mean RSS (MiB)", "采样峰值 / Max sampled RSS (MiB)",
    "平均内存占用 / Mean physical footprint (MiB)", "采样峰值 / Max sampled footprint (MiB)",
    "中断唤醒 / Interrupt wakeups (1/s)", "处理器退出空闲 / Package idle wakeups (1/s)",
    "磁盘读取 / Disk read (MiB)", "磁盘写入 / Disk written (MiB)"
]

func measure(seconds: Int) -> Bool {
    let matches = findProcesses()
    var targets: [String: pid_t] = [:]
    var samples: [String: [Sample]] = [:]
    for name in names {
        let ids = matches[name] ?? []
        guard ids.count == 1, let pid = ids.first else {
            print("\(name) 匹配数 / Matches = \(ids.count). 需要唯一主进程 / Expected one main process.")
            continue
        }
        targets[name] = pid
    }
    guard !targets.isEmpty else { return false }
    let start = ProcessInfo.processInfo.systemUptime
    for offset in 0...seconds {
        let delay = start + Double(offset) - ProcessInfo.processInfo.systemUptime
        if delay > 0 { Thread.sleep(forTimeInterval: delay) }
        for (name, pid) in targets {
            if let sample = Sample(pid) { samples[name, default: []].append(sample) }
        }
    }

    let columns: [[String]] = names.map { name in
        let readings = samples[name] ?? []
        if readings.count == seconds + 1, let values = metrics(readings) { return values }
        if targets[name] != nil {
            print("\(name) 读取失败或进程已退出 / Read failed or process exited.")
        }
        return Array(repeating: "N/A", count: labels.count)
    }
    print("主进程每秒采样一次 / Main processes sampled once per second (n = \(seconds + 1))")
    print("\n| 指标 / Metric | \(names.joined(separator: " | ")) |")
    print("|---|---:|---:|")
    for (index, label) in labels.enumerated() {
        print("| \(label) | \(columns.map { $0[index] }.joined(separator: " | ")) |")
    }
    print("\n仅代表本次场景 / Applies only to this workload.")
    return columns.allSatisfy { !$0.contains("N/A") }
}

let arguments = CommandLine.arguments.dropFirst()
guard arguments.count <= 1, let seconds = Int(arguments.first ?? "30"), (1...3600).contains(seconds) else {
    print("用法 / Usage  swift Benchmarks/compare.swift [1...3600]")
    exit(arguments.first == "--help" ? 0 : 2)
}
exit(measure(seconds: seconds) ? 0 : 1)
