/**
 * [INPUT]: 以可变读数和身份变化模拟外屏的音量与静音通道。
 * [OUTPUT]: 验证限幅顺序、量程取整、读回、换屏与无效输入。
 * [POS]: 仅测试单次硬件事务。测试期间不访问真实设备。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class MonitorAudioTests: XCTestCase {
    func testOrderedStepsClampBeforeReversingAndRoundOnce() throws {
        var value = DDCReading(current: 39, maximum: 40)
        let command = MonitorAudio.volume([0.1, -0.02, -0.02])
        XCTAssertEqual(command.feature, .volume)
        var writes = [UInt16]()
        let result = try command.apply(current: { true }, read: { value }) { raw in
            writes.append(raw)
            value = DDCReading(current: raw, maximum: 40)
        }
        XCTAssertEqual(writes, [38])
        XCTAssertEqual(result, value)
        let minimum = DDCReading(current: 0, maximum: 40)
        XCTAssertEqual(try MonitorAudio.volume([-0.5]).apply(current: { true }, read: { minimum },
                                                            write: { _ in XCTFail() }), minimum)
    }

    func testToggleUsesOnlyDefinedMuteValues() throws {
        let command = MonitorAudio.toggleMute
        XCTAssertEqual(command.feature, .mute)
        var mute = DDCReading(current: 2, maximum: 0)
        for expected: UInt16 in [1, 2] {
            let result = try command.apply(current: { true }, read: { mute }) {
                mute = DDCReading(current: $0, maximum: 0)
            }
            XCTAssertEqual(result.current, expected)
        }
        for raw: UInt16 in [0, 3, 255] {
            XCTAssertThrowsError(try command.apply(current: { true }, read: { .init(current: raw, maximum: 2) },
                                                   write: { _ in XCTFail() }))
        }
    }

    func testOutOfRangeValuesNeverWrite() {
        for (step, maximum) in [(0.1, 0), (0.1, 3), (Double.nan, 10), (1.1, 10)] {
            XCTAssertThrowsError(try MonitorAudio.volume([step]).apply(current: { true }, read: {
                .init(current: 4, maximum: UInt16(maximum))
            }, write: { _ in XCTFail() }))
        }
    }

    func testReplacementStopsBeforeEachBusOperation() {
        for failedCheck in 1...4 {
            var checks = 0, reads = 0, writes = 0
            XCTAssertThrowsError(try MonitorAudio.toggleMute.apply(current: {
                checks += 1
                return checks != failedCheck
            }, read: {
                reads += 1
                return .init(current: UInt16(reads), maximum: 2)
            }, write: { _ in writes += 1 })) { error in
                XCTAssertEqual(error as? HardwareError, .noDevice)
            }
            XCTAssertEqual(reads, [0, 1, 1, 2][failedCheck - 1])
            XCTAssertEqual(writes, failedCheck > 2 ? 1 : 0)
        }
    }

    func testNoSuccessOnStaleReadbackOrChangedRange() {
        for wrong in [DDCReading(current: 5, maximum: 10), .init(current: 6, maximum: 20)] {
            var value = DDCReading(current: 5, maximum: 10)
            XCTAssertThrowsError(try MonitorAudio.volume([0.1]).apply(current: { true }, read: { value },
                                                                    write: { _ in value = wrong })) { error in
                XCTAssertEqual(error as? HardwareError, .writeFailed)
            }
        }
    }
}
