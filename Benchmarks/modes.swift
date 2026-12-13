/**
 * [INPUT]: 用 64 个桌面尺寸、两种密度与五种刷新率构造模式。ModeFilter 执行六类查询。
 * [OUTPUT]: 对每次查询逐项核对完整模式与顺序，报告单次耗时及本进程首尾记账内存。
 * [POS]: 独立编入两版筛选器。不读设备或用户设置，不包含表格绘制。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Darwin
import Foundation

@main
enum ModeProbe {
    enum Failure: Error { case counters, unexpectedResult(String) }

    private static func footprint() throws -> Double {
        guard let value = ProcessMeter.usage(getpid()) else { throw Failure.counters }
        return Double(value.ri_phys_footprint) / 1_048_576
    }

    static func main() throws {
        var modes = [DisplayMode]()
        for step in 64..<128 {
            for factor in [1, 2] {
                for rate in [0, 50_000, 59_940, 60_000, 120_000] {
                    let x = 16 * step, y = 9 * step
                    modes.append(DisplayMode(width: x, height: y, pixelWidth: x * factor, pixelHeight: y * factor,
                                             milliHz: rate))
                }
            }
        }
        let cases: [(String, [DisplayMode])] = [
            ("", modes),
            ("1920 × 1080", modes.filter { $0.width == 1920 }),
            ("HiDPI", modes.filter(\.hiDPI)),
            ("16:9 120Hz", modes.filter { $0.milliHz == 120_000 }),
            ("200% hidpi", modes.filter { $0.width == 1920 && $0.hiDPI }),
            ("6016x3384", [])
        ]
        let repetitions = 100
        let baseline = try footprint()
        func checkRound() throws {
            for (query, expected) in cases {
                let found = ModeFilter(query: query).results(in: modes, favorites: [], nativeWidth: 3840)
                guard found == expected else { throw Failure.unexpectedResult(query) }
            }
        }
        try autoreleasepool { try checkRound() }
        let warm = try footprint()
        let start = DispatchTime.now().uptimeNanoseconds
        for _ in 0..<repetitions { try autoreleasepool { try checkRound() } }
        let elapsed = DispatchTime.now().uptimeNanoseconds - start
        let end = try footprint()
        let count = repetitions * cases.count
        print("档位 / Modes", modes.count, "查询 / Queries", count)
        print(String(format: "单次均值 / Mean ms %.3f · 初始、预热、结束 / Initial, warm, final MiB %.3f %.3f %.3f",
                     Double(elapsed) / Double(count) / 1e6, baseline, warm, end))
    }
}
