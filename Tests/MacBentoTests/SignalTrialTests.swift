/**
 * [INPUT]: 合成 SkyLight 四字记录、IOAV 色彩编号和按时间排列的链路读数。
 * [OUTPUT]: 验证当前索引、格式筛选、写入前复核、双读确认、撤销时限、占用互斥和外部冲突。
 * [POS]: 只测试格式规则和试用互斥。不读取设备，不创建窗口，不调用系统写入。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class SignalTrialTests: XCTestCase {
    @MainActor func testSignalAndXDRReservationsCannotReleaseEachOther() async throws {
        let trial = DisplayTrial.shared
        XCTAssertTrue(trial.reserve(.signal))
        defer { trial.release(.signal); trial.release(.xdr) }
        XCTAssertFalse(trial.reserve(.xdr))
        trial.release(.xdr)
        XCTAssertTrue(trial.busy)
        trial.release(.signal)
        XCTAssertFalse(trial.busy)
        XCTAssertTrue(trial.reserve(.xdr))
        trial.release(.signal)
        XCTAssertFalse(trial.reserve(.signal))
    }

    private let rgb = SignalMode(depth: 8, range: 1, transfer: 0, encoding: 0)
    private let video = SignalMode(depth: 10, range: 0, transfer: 0, encoding: 3)
    private let hdr = SignalMode(depth: 10, range: 1, transfer: 2, encoding: 0)

    private func link(_ selected: Int32, mode: Int32 = 12) -> SignalLink {
        SignalLink(mode: mode, formats: [rgb, video, hdr], selected: selected)!
    }

    private func plan() -> SignalChange {
        SignalChange(before: link(0), proposed: video)!
    }

    func testReadSelectedBeforeDeduplicationAndEncodeRegisterPair() throws {
        let data: [UInt32] = [8, 1, 0, 0, 8, 1, 0, 0, 10, 0, 0, 3]
        let result = try XCTUnwrap(SignalLink.decode(mode: 4, words: data, count: 3, selected: 2))
        XCTAssertEqual(result.active, video)
        XCTAssertEqual(result.formats, [rgb, video])
        XCTAssertEqual(rgb.low, 0x0000_0001_0000_0008)
        XCTAssertEqual(video.high, 0x0000_0003_0000_0000)
        XCTAssertEqual(hdr.high, 2)
        XCTAssertTrue(video.title.contains("4:2:0"))
        XCTAssertTrue(video.title.contains("有限"))
    }

    func testRejectsMissingSelectionAndMalformedTables() {
        let data: [UInt32] = [8, 1, 0, 0]
        for (count, index): (Int32, Int32) in [(0, 0), (1, -1), (1, 1), (2, 0), (4097, 0), (.max, 0)] {
            XCTAssertNil(SignalLink.decode(mode: 0, words: data, count: count, selected: index))
        }
        XCTAssertNil(SignalLink.decode(mode: -1, words: data, count: 1, selected: 0))
        XCTAssertNil(SignalLink(mode: 1, formats: [], selected: 0))
    }

    func testIOAVRangeAndSamplingUseDifferentCodePoints() {
        func candidate(_ encoding: Int, _ levels: Int) -> SignalMode? {
            SignalMode.ioAV(depth: 10, levels: levels, transfer: 0, encoding: encoding)
        }
        XCTAssertEqual(candidate(1, 1), video)
        XCTAssertEqual(candidate(3, 0), SignalMode(depth: 10, range: 1, transfer: 0, encoding: 1))
        XCTAssertNil(candidate(8, 0))
        XCTAssertNil(candidate(1, 2))
        XCTAssertNil(candidate(-1, 0))
    }

    func testCurrentMustBeRestorableAndRequestBothKnownAndOffered() throws {
        let unknown = SignalMode(depth: 10, range: 1, transfer: 2, encoding: 99)
        XCTAssertNil(SignalChange(before: link(0), proposed: hdr))
        XCTAssertNil(SignalChange(before: link(0), proposed: rgb))
        let limited = try XCTUnwrap(SignalLink(mode: 12, formats: [rgb, unknown], selected: 0))
        XCTAssertNil(SignalChange(before: limited, proposed: video))
        XCTAssertNil(SignalChange(before: limited, proposed: unknown))
        XCTAssertEqual(link(0).choices(allowed: [rgb, video, hdr]), [video])
        XCTAssertTrue(link(0).choices(allowed: [video]).isEmpty)
        XCTAssertTrue(link(0).choices(allowed: [rgb]).isEmpty)
        let activeUnknown = try XCTUnwrap(SignalLink(mode: 12, formats: [unknown, hdr], selected: 0))
        XCTAssertNil(SignalChange(before: activeUnknown, proposed: hdr))
    }

    func testWriteRequiresOriginalDesktopSelectionAndSafeModesInBothDirections() {
        let trial = plan()
        XCTAssertTrue(trial.canWrite(video, on: link(0), allowed: [rgb, video]))
        XCTAssertTrue(trial.canWrite(rgb, on: link(1), allowed: [rgb, video]))
        XCTAssertFalse(trial.canWrite(rgb, on: link(1, mode: 17), allowed: [rgb, video]))
        XCTAssertFalse(trial.canWrite(rgb, on: link(2), allowed: [rgb, video, hdr]))
        XCTAssertFalse(trial.canWrite(video, on: link(0), allowed: [video]))
        XCTAssertFalse(trial.canWrite(hdr, on: link(1), allowed: [rgb, video, hdr]))
    }

    func testTwoReadbacksAndDeadlineOverrideKeep() {
        var trial = plan()
        XCTAssertEqual(trial.inspect(link(1), elapsed: .seconds(1)), .wait)
        XCTAssertEqual(trial.inspect(nil, elapsed: .seconds(2)), .wait)
        XCTAssertEqual(trial.inspect(link(1), elapsed: .seconds(3)), .wait)
        XCTAssertEqual(trial.inspect(link(1), elapsed: .seconds(4)), .offer)
        XCTAssertEqual(trial.inspect(link(1), elapsed: .seconds(15)), .revert)
        XCTAssertEqual(trial.inspect(link(1), elapsed: .seconds(16)), .wait)
        XCTAssertEqual(trial.inspect(link(0), elapsed: .seconds(17)), .wait)
        XCTAssertEqual(trial.inspect(link(0), elapsed: .seconds(18)), .restored)
    }

    func testLateSwitchAfterCancellationIsRevertedOnlyOnce() {
        var trial = plan()
        XCTAssertEqual(trial.inspect(link(0), elapsed: .zero, cancel: true), .wait)
        XCTAssertEqual(trial.inspect(link(1), elapsed: .seconds(1)), .revert)
        XCTAssertEqual(trial.inspect(link(1), elapsed: .seconds(2)), .wait)
        XCTAssertEqual(trial.inspect(link(1), elapsed: .seconds(7)), .failed)
    }

    func testThirdPartySelectionOrDesktopChangeWins() {
        for other in [link(2), link(1, mode: 10)] {
            var trial = plan()
            XCTAssertEqual(trial.inspect(other, elapsed: .seconds(15)), .conflict)
        }
        var absent = plan()
        XCTAssertEqual(absent.inspect(nil, elapsed: .seconds(15)), .wait)
        XCTAssertEqual(absent.inspect(nil, elapsed: .seconds(21)), .failed)
    }
}
