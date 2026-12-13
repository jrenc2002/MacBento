/**
 * [INPUT]: 模拟显示器的能力、读数、设备变化和写入响应。命令行传入独立的 HDR 或旋转值。
 * [OUTPUT]: 验证显式目标、角度范围、稳定读回、冲突、取消与恢复。
 * [POS]: Advanced 与 Commands 的交界测试。写入与计时只作用于内存对象。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class DisplayAdjustmentTests: XCTestCase {
    func testExplicitSingleAdjustment() {
        let start = ["set", "-displayID=2"]
        for options in [["-hdr=on"], ["-hdr", "-value=off"], ["-rotation=0"], ["-rotation=270"],
                        ["-rotation=180"], ["-rotation=90"], ["-rotation=-90", "-offset"], ["-offset", "-rotation=270"]] {
            XCTAssertNotNil(CommandAction(start + options), "\(options)")
            XCTAssertNil(CommandAction(["set"] + options))
        }
        for options in [["-hdr=1"], ["-rotation=45"], ["-rotation=360"], ["-rotation=-90"],
                        ["-rotation=0", "-offset"], ["-offset", "-rotation=-360"], ["-rotation=90", "-min=0"],
                        ["-rotation=90", "-max=360"], ["-hdr=on", "-offset"], ["-rotation=90", "-hdr=on"],
                        ["-hdr=off", "-resolution=800x600"], ["-hdr=on", "-hdr=on"], ["-rotation=99%"]] {
            XCTAssertNil(CommandAction(start + options), "\(options)")
        }
    }

    func testQuarterTurnsWrapOnlyForOffsets() throws {
        for old in DisplayAdjustment.angles {
            for turn: Int32 in [-270, -180, -90, 90, 180, 270] {
                let cmd = DisplayAdjustment.rotation(turn, offset: true)
                let pair = try cmd.values(in: .init(angle: old, canRotate: true))
                XCTAssertEqual(pair.original, .rotation(old))
                XCTAssertEqual(pair.requested, .rotation((old + turn + 360) % 360))
            }
        }
        let absolute = DisplayAdjustment.rotation(0, offset: false)
        XCTAssertThrowsError(try absolute.values(in: .init(angle: 90)))
        XCTAssertThrowsError(try absolute.values(in: .init(angle: 41, canRotate: true)))
        XCTAssertThrowsError(try DisplayAdjustment.hdr(true).values(in: .init(canSetHDR: true)))
        XCTAssertThrowsError(try DisplayAdjustment.hdr(true).values(in: .init(hdr: false)))
    }

    @MainActor private final class Probe {
        let state = AdvancedCapabilities(angle: 0, canRotate: true, hdr: false, canSetHDR: true)
        var current: AdvancedSetting? = .rotation(0)
        var writes: [AdvancedSetting] = []
        var ticks = 0
        var online = true
        var step: (Int) throws -> Void = { _ in }

        func apply(_ change: DisplayAdjustment = .rotation(-90, offset: true)) async throws -> AdvancedSetting {
            let io = AdjustmentIO(matches: { self.online }, read: { _ in self.current }, write: { value in
                self.writes.append(value)
            }, wait: {
                self.ticks += 1
                try self.step(self.ticks)
            })
            return try await io.apply(change, state: state)
        }

        func expect(_ issue: DisplayAdjustment.Issue) async {
            do {
                _ = try await apply()
                XCTFail("未拒绝异常切换")
            } catch {
                XCTAssertEqual(error as? DisplayAdjustment.Issue, issue)
            }
        }
    }

    @MainActor func testOnlyTwoConsecutiveSamplesConfirm() async throws {
        let p = Probe()
        p.current = .hdr(false)
        p.step = { [unowned p] tick in p.current = tick == 2 ? nil : .hdr(true) }
        let result = try await p.apply(.hdr(true))
        XCTAssertEqual(result, .hdr(true))
        XCTAssertEqual(p.writes, [.hdr(true)])
        XCTAssertEqual(p.ticks, 4)
    }

    @MainActor func testAlreadyActiveAndStaleSnapshotsNeverWrite() async throws {
        let p = Probe()
        let value = try await p.apply(.rotation(0, offset: false))
        XCTAssertEqual(value, .rotation(0))
        p.current = .rotation(90)
        await p.expect(.changed)
        XCTAssertTrue(p.writes.isEmpty)
        XCTAssertEqual(p.ticks, 0)
    }

    @MainActor func testNeverUndoOnReplacementOrOtherWritersChange() async {
        for replaced in [false, true] {
            let p = Probe()
            p.step = { [unowned p] _ in
                if replaced { p.online = false }
                else { p.current = .rotation(180) }
            }
            await p.expect(.changed)
            XCTAssertEqual(p.writes, [.rotation(270)])
        }
    }

    @MainActor func testTimeoutRestoresAndChecksOldSetting() async {
        let p = Probe()
        await p.expect(.restored)
        XCTAssertEqual(p.writes, [.rotation(270), .rotation(0)])
        XCTAssertEqual(p.ticks, 22)
        let failed = Probe()
        failed.step = { [unowned failed] tick in if tick > 20 { failed.current = .rotation(270) } }
        await failed.expect(.unknown)
        XCTAssertEqual(failed.writes, [.rotation(270), .rotation(0)])
    }

    @MainActor func testUnknownReadbackStopsFurtherWrites() async {
        let p = Probe()
        p.step = { [unowned p] _ in p.current = nil }
        await p.expect(.unknown)
        XCTAssertEqual(p.writes, [.rotation(270)])
    }

    @MainActor func testCancelAfterFirstWriteChecksRestorationBeforeReturning() async {
        let p = Probe()
        p.step = { [unowned p] tick in
            if tick == 1 {
                p.current = .rotation(270)
                withUnsafeCurrentTask { $0?.cancel() }
            } else { p.current = .rotation(0) }
        }
        let job = Task { try await p.apply() }
        do {
            _ = try await job.value
            XCTFail("取消后不应报告成功")
        } catch { XCTAssertTrue(error is CancellationError) }
        XCTAssertEqual(p.writes, [.rotation(270), .rotation(0)])
        XCTAssertEqual(p.ticks, 3)
    }
}
