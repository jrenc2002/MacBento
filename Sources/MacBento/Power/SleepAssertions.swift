/**
 * [INPUT]: IOKit 按进程返回电源请求。BatterySnapshot 校验整数类型，拒绝布尔值和小数。
 * [OUTPUT]: SleepAssertions 按进程汇总已开启的防休眠请求。读取失败返回 nil，成功但无请求保留空列表。
 * [POS]: Power 只读边界。原始字典随本次读取释放。只保留进程编号、短名称、分类计数和读取时间。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation
import IOKit.pwr_mgt

struct SleepAssertions: Sendable {
    enum Kind: String, CaseIterable, Sendable {
        case display = "保持亮屏"
        case idle = "阻止 Mac 空闲休眠"
        case system = "阻止系统睡眠"
        case network = "网络连接保活"

        init?(_ record: NSDictionary) {
            guard BatterySnapshot.integer(record[kIOPMAssertionLevelKey]) == Int(kIOPMAssertionLevelOn)
            else { return nil }
            // 与 pmset 一致，系统重分类后的类型优先。磁盘请求与用户活动不代表防休眠。
            switch (record["AssertionTrueType"] ?? record[kIOPMAssertionTypeKey]) as? String {
            case kIOPMAssertionTypePreventUserIdleDisplaySleep, kIOPMAssertionTypeNoDisplaySleep: self = .display
            case kIOPMAssertionTypePreventUserIdleSystemSleep, kIOPMAssertionTypeNoIdleSleep: self = .idle
            case kIOPMAssertionTypePreventSystemSleep: self = .system
            case kIOPMAssertNetworkClientActive: self = .network
            default: return nil
            }
        }
    }

    struct Owner: Identifiable, Sendable {
        let id: Int32
        let name: String?
        let counts: [Kind: Int]
    }

    let sampledAt: Date
    let owners: [Owner]

    init(byProcess: NSDictionary, sampledAt: Date = Date()) {
        self.sampledAt = sampledAt
        var owners: [Owner] = []
        for (key, value) in byProcess {
            guard let number = BatterySnapshot.integer(key), let pid = Int32(exactly: number), pid >= 0,
                  let records = value as? NSArray else { continue }
            var counts: [Kind: Int] = [:]
            var name: String?
            for case let record as NSDictionary in records {
                guard let kind = Kind(record) else { continue }
                counts[kind, default: 0] += 1
                // 使用同一时刻的短名称，避免退出后编号复用。缺失时只显示编号。
                if name == nil, let short = record["Process Name"] as? String,
                   !short.isEmpty, !short.contains("/"), short.rangeOfCharacter(from: .controlCharacters) == nil {
                    name = short
                }
            }
            guard !counts.isEmpty else { continue }
            owners.append(Owner(id: pid, name: name, counts: counts))
        }
        self.owners = owners.sorted { $0.id < $1.id }
    }

    // MARK: - 只在展开或手动刷新时调用。一次性读取不创建电源请求。
    static func read() async -> Self? {
        guard !Task.isCancelled else { return nil }
        var raw: Unmanaged<CFDictionary>?
        let status = IOPMCopyAssertionsByProcess(&raw)
        guard let values = raw?.takeRetainedValue(), status == kIOReturnSuccess else { return nil }
        return Self(byProcess: values as NSDictionary)
    }
}
