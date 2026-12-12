/**
 * [INPUT]: 使用构造的 DDC/CI 报文和 EDID 字节。
 * [OUTPUT]: 验证硬件寻址、校验、量程换算与答复拒绝规则。
 * [POS]: Hardware 离线回归。测试不连接显示器，也不写入设置。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import OpenBetterDisplay

final class HardwareTests: XCTestCase {
    private let reply: [UInt8] = [0x6E, 0x88, 0x02, 0, 0x10, 0, 0x01, 0x90, 0x01, 0x2C, 0x18]

    func testPacketsIncludeAddressInChecksum() {
        XCTAssertEqual(DDC.request(.brightness), [0x82, 1, 0x10, 0xAC])
        XCTAssertEqual(DDC.request(.brightness, value: 258), [0x84, 3, 0x10, 1, 2, 0xAB])
    }

    func testNonPercentageBrightness() throws {
        let reading = try DDC.decode(reply, for: .brightness)
        XCTAssertEqual(reading.current, 300)
        XCTAssertEqual(reading.maximum, 400)
        XCTAssertEqual(reading.fraction, 0.75)
        XCTAssertEqual(try reading.scaled(to: 0.625), 250)
        XCTAssertThrowsError(try reading.scaled(to: .nan))
        XCTAssertThrowsError(try reading.scaled(to: 1.1))
    }

    func testRejectWrongOrCorruptReplies() {
        XCTAssertThrowsError(try DDC.decode(reply, for: .contrast))
        XCTAssertThrowsError(try DDC.decode(Array(reply.dropLast()), for: .brightness))
        var damaged = reply
        damaged[9] = 0
        XCTAssertThrowsError(try DDC.decode(damaged, for: .brightness))
        damaged[10] = damaged.dropLast().reduce(0x50, ^)
        damaged[3] ^= 1
        damaged[10] ^= 1
        XCTAssertThrowsError(try DDC.decode(damaged, for: .brightness))
    }

    func testDiscreteInputsAreNotPercentageValues() throws {
        var input: [UInt8] = [0x6E, 0x88, 2, 0, 0x60, 0, 0, 3, 0, 0x11]
        input.append(input.reduce(0x50, ^))
        let reading = try DDC.decode(input, for: .input)
        XCTAssertEqual(reading.current, 17)
        XCTAssertNil(reading.fraction)
    }

    func testEDIDByteOrderAndCorruption() throws {
        var bytes: [UInt8] = [0, 255, 255, 255, 255, 255, 255, 0, 1, 2, 3, 4, 5, 6, 7, 8]
        bytes += [UInt8](repeating: 0, count: 111)
        bytes.append(0 &- bytes.reduce(0, &+))
        let identity = try XCTUnwrap(MonitorIdentity(edid: Data(bytes)))
        XCTAssertEqual(identity.vendor, 0x0102)
        XCTAssertEqual(identity.product, 0x0403)
        XCTAssertEqual(identity.serial, 0x08070605)
        bytes[127] ^= 1
        XCTAssertNil(MonitorIdentity(edid: Data(bytes)))
        XCTAssertEqual(MonitorIdentity(uncheckedEDID: Data(bytes)), identity)
        XCTAssertNil(MonitorIdentity(edid: Data(bytes.prefix(127))))
    }
}
