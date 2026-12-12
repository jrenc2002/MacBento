/**
 * [INPUT]: 合成 CPU 计数、虚拟内存页和多接口的累计字节数。
 * [OUTPUT]: 验证全机负载、内存估算和网速，覆盖回绕、重置、接口切换与缺失值。
 * [POS]: Activity 的离线采样测试。不读取本机应用、网卡或文件。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Darwin
import XCTest
@testable import MacBento

final class SystemMeterTests: XCTestCase {
    typealias Ticks = SystemMeter.Ticks
    typealias Traffic = SystemMeter.Traffic

    func testCPURelativeToAllTicksIncludingNice() {
        let previous = Ticks(user: 700, system: 30, idle: 20, nice: 6)
        let current = Ticks(user: 760, system: 60, idle: 320, nice: 16)
        XCTAssertNil(current.percent(after: nil))
        XCTAssertNil(current.percent(after: current))
        XCTAssertEqual(current.percent(after: previous), 25)
        let idle = Ticks(user: 700, system: 30, idle: 40, nice: 6)
        XCTAssertEqual(idle.percent(after: previous), 0)
    }

    func testWrappedCPUCounter() {
        let previous = Ticks(user: .max, system: 0, idle: 0, nice: 0)
        let current = Ticks(user: 1, system: 0, idle: 2, nice: 0)
        XCTAssertEqual(current.percent(after: previous), 50)
    }

    func testMemoryExcludesPurgeablePagesAndFileCache() {
        var stats = vm_statistics64_data_t()
        stats.internal_page_count = 45
        stats.purgeable_count = 5
        stats.external_page_count = 20
        stats.wire_count = 8
        stats.compressor_page_count = 2
        stats.total_uncompressed_pages_in_compressor = 100
        for size: UInt64 in [4096, 16384] {
            XCTAssertEqual(SystemMeter.usedBytes(stats, pageSize: size, total: 128 * size), 50 * size)
            XCTAssertNil(SystemMeter.usedBytes(stats, pageSize: size, total: 49 * size))
        }
        stats.purgeable_count = 46
        XCTAssertNil(SystemMeter.usedBytes(stats, pageSize: 4096, total: 1_000_000))
    }

    func testNetworkExcludesTunnelsBridgesLoopbackAndInactiveLinks() {
        let active = UInt32(IFF_UP | IFF_RUNNING)
        XCTAssertEqual(Traffic.link("en12", flags: active), 12)
        for name in ["lo0", "utun4", "bridge0", "awdl0", "en", "en1.1", "en-2"] {
            XCTAssertNil(Traffic.link(name, flags: active))
        }
        for flags in [UInt32(IFF_UP), UInt32(IFF_RUNNING), active | UInt32(IFF_LOOPBACK), active | UInt32(IFF_POINTOPOINT)] {
            XCTAssertNil(Traffic.link("en0", flags: flags))
        }
    }

    func testNetworkDeltasAcrossInterfacesAndVariableInterval() throws {
        let previous = Traffic(time: 1_000, links: [0: .init(received: 40, sent: 5), 1: .init(received: 80, sent: 25)])
        let current = Traffic(time: 2_500_001_000, links: [0: .init(received: 190, sent: 35), 1: .init(received: 180, sent: 45)])
        let rate = try XCTUnwrap(current.rate(after: previous))
        XCTAssertEqual(rate.received, 100)
        XCTAssertEqual(rate.sent, 20)
        XCTAssertNil(current.rate(after: nil))
        XCTAssertNil(current.rate(after: current))
    }

    func testNetworkDiscontinuitiesNeedANewBaseline() {
        let previous = Traffic(time: 1_000, links: [0: .init(received: 160, sent: 90)])
        XCTAssertNil(Traffic(time: 2_000, links: [:]).rate(after: previous))
        XCTAssertNil(Traffic(time: 2_000, links: [0: .init(received: 100, sent: 120)]).rate(after: previous))
        XCTAssertNil(Traffic(time: 2_000, links: [1: .init(received: 4000, sent: 4000)]).rate(after: previous))
    }
}
