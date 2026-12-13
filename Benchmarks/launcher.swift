/**
 * [INPUT]: QuickCalculation 接收固定搜索词。ProcessMeter 只读取本进程的记账内存。
 * [OUTPUT]: 报告一万次解析的平均用时及首轮和末轮的内存增量。每次核对返回值。
 * [POS]: 独立编入两版解析器。分别测量普通搜索、原有计算和时间命令。排除界面、应用索引与剪贴板。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Darwin
import Foundation

@main
enum LauncherProbe {
    private enum Failure: Error { case counters, unexpectedResult, unknownScenario }

    private static func footprint() throws -> Int {
        guard let value = ProcessMeter.usage(getpid()) else { throw Failure.counters }
        return Int(value.ri_phys_footprint)
    }

    // 每个场景用新进程。显式偏移量使历史日期不受本地时区和夏令时影响。
    static func main() throws {
        guard CommandLine.arguments.count == 2 else { throw Failure.unknownScenario }
        let scenario = CommandLine.arguments[1]
        let samples: [(String, String?)]
        switch scenario {
        case "search":
            samples = [("活动监控", nil), ("Safari", nil), ("2024-01-01", nil), ("Xcode 16", nil)]
        case "calculate":
            samples = [("27 英寸转厘米", "68.58 cm"), ("(12.5 + 3.5) × 4", "64"),
                       ("200 × 15%", "30"), ("2560px / 2", "1280 px")]
        case "time":
            samples = [("时间 1970-01-01T00:00:00Z", "0"), ("unix 2024-01-01T08:00:00.123+08:00", "1704067200123"),
                       ("time 1969-12-31T23:59:59.999Z", "-1"), ("时间戳 2024-01-01 00:00:00Z", "1704067200")]
        default: throw Failure.unknownScenario
        }
        let total = 10_000
        let initial = try footprint()
        var first = initial
        let start = DispatchTime.now()
        for index in 0..<total {
            let (query, expected) = samples[index % samples.count]
            let value = autoreleasepool { QuickCalculation.evaluate(query) }
            guard value == expected else { throw Failure.unexpectedResult }
            if index == samples.count - 1 { first = try footprint() }
        }
        let elapsed = DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds
        let final = try footprint()
        print(scenario, total, Double(elapsed) / Double(total) / 1000, (first - initial) / 1024, (final - initial) / 1024)
    }
}
