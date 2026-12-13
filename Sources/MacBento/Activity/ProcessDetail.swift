/**
 * [INPUT]: ProcessReading 锁定列表记录的编号和启动时刻。Darwin 提供任务、父进程及子进程编号。
 * [OUTPUT]: ProcessDetail 仅返回通过身份复核的线程数、运行时长和亲属进程。读不到的值保留缺测。
 * [POS]: Activity 的按需明细。单独读取用户选中的进程，父子名称只复用同一帧中身份相符的短名称。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Darwin
import Foundation

struct ProcessIdentity: Equatable, Sendable {
    let pid: pid_t
    let started: UInt64

    init(_ row: ProcessReading) {
        pid = row.id
        started = row.started
    }

    func resolve(in rows: [ProcessReading]) -> ProcessReading? {
        rows.first { $0.id == pid && $0.started == started }
    }
}

struct ProcessDetail: Sendable {
    static let childLimit = 16
    let threads: Int32?
    let running: Int32?
    let uptime: UInt64?
    let parent: pid_t?
    let children: [pid_t]?
    let truncated: Bool
    var names: [pid_t: String] = [:]

    // MARK: - 操作系统未能返回完整结构时不猜测。短名称只来自原快照，不读取命令行。
    static func sample(_ row: ProcessReading, rows: [ProcessReading]) async -> Self? {
        read(row, rows: rows, start: { ProcessMeter.usage($0)?.ri_proc_start_abstime }, task: { id in
            var value = proc_taskallinfo()
            let size = Int32(MemoryLayout.size(ofValue: value))
            guard proc_pidinfo(id, PROC_PIDTASKALLINFO, 0, &value, size) == size else { return nil }
            return value
        }, list: { id in
            var ids = [pid_t](repeating: 0, count: childLimit + 1)
            let bytes = ids.withUnsafeMutableBytes { buffer in
                proc_listpids(UInt32(PROC_PPID_ONLY), UInt32(id), buffer.baseAddress, Int32(buffer.count))
            }
            return childIDs(ids, bytes: Int(bytes))
        }, now: UInt64(max(0, Date().timeIntervalSince1970)))
    }

    static func childIDs(_ buffer: [pid_t], bytes: Int) -> [pid_t]? {
        let size = MemoryLayout<pid_t>.stride
        guard bytes >= 0, bytes.isMultiple(of: size), bytes / size <= buffer.count else { return nil }
        return Array(buffer.prefix(bytes / size))
    }

    static func read(_ row: ProcessReading, rows: [ProcessReading],
                     start: (pid_t) -> UInt64?, task: (pid_t) -> proc_taskallinfo?,
                     list: (pid_t) -> [pid_t]?, now: UInt64) -> Self? {
        guard !Task.isCancelled, row.id > 0, row.started > 0, start(row.id) == row.started,
              let info = task(row.id), info.pbsd.pbi_pid == UInt32(row.id) else { return nil }
        let count = info.ptinfo.pti_threadnum
        let running = info.ptinfo.pti_numrunning
        let birth = info.pbsd.pbi_start_tvsec
        let parent = pid_t(exactly: info.pbsd.pbi_ppid)
        let ids = list(row.id)
        let children = ids.map { Array(Set($0.filter { $0 > 0 && $0 != row.id }).sorted().prefix(childLimit)) }
        var result = Self(threads: count >= 0 ? count : nil,
                          running: (running >= 0 && running <= count) ? running : nil,
                          uptime: birth > 0 && birth <= now ? now - birth : nil,
                          parent: parent == row.id ? nil : parent,
                          children: children, truncated: (ids?.count ?? 0) > childLimit)
        // 亲属编号也会复用。只在同一帧中找到且启动标记仍相等时显示名称。
        let family = (result.children ?? []) + [result.parent].compactMap { $0 }
        for id in family {
            guard !Task.isCancelled else { return nil }
            if let relative = rows.first(where: { $0.id == id }), relative.started > 0, start(id) == relative.started {
                result.names[id] = relative.name
            }
        }
        guard !Task.isCancelled, start(row.id) == row.started else { return nil }
        return result
    }
}
