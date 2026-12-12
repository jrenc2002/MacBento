/**
 * [INPUT]: 合成 HDMI 厂商块、播放地址掩码与内存中的发送通道。
 * [OUTPUT]: 验证只读检测、地址与屏幕歧义、指令范围、发送标志、按键松开及热插拔拒绝。
 * [POS]: Hardware 协议回归。不打开设备，不访问用户屏幕、总线或偏好。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class CECTests: XCTestCase {
    private final class Channel: CECChannel {
        var capable: UInt16 = 1
        var control: UInt16 = 1
        var mask: UInt16 = 0x8010
        var busy = false
        var flags: UInt16 = 0
        var ignoreClear = false
        var outcomes: [UInt16] = []
        var failStart = false
        var reads: [CECRegister] = []
        var writes: [CECTransfer] = []
        var waits = 0

        func read(_ register: CECRegister) throws -> UInt16 {
            reads.append(register)
            switch register {
            case .capability: return capable
            case .control: return control
            case .logicalMask: return mask
            case .flags: return flags
            case .transmit: return busy ? 0x80 : 0
            }
        }

        func write(_ step: CECTransfer) throws {
            writes.append(step)
            switch step {
            case .clearTransmitFlags:
                if !ignoreClear { flags &= 0x0f }
            case .stage: break
            case .send:
                if failStart { failStart = false; throw CECError.write }
                flags |= outcomes.isEmpty ? 0x10 : outcomes.removeFirst()
            }
        }

        func wait() { waits += 1 }

        var staged: [[UInt8]] { writes.filter { $0.address == 0x3020 }.map(\.bytes) }
        var triggers: [[UInt8]] { writes.filter { $0.address == 0x3003 }.map(\.bytes) }
    }

    private func edid(_ addresses: [UInt16] = [0x2000], product: UInt8 = 8, truncated: Bool = false) -> Data {
        func block(_ bytes: [UInt8]) -> [UInt8] {
            var result = bytes + [UInt8](repeating: 0, count: 127 - bytes.count)
            result.append(0 &- result.reduce(0, &+))
            return result
        }
        var base: [UInt8] = [0, 255, 255, 255, 255, 255, 255, 0, 0x42, 0x12, product]
        base += [UInt8](repeating: 0, count: 126 - base.count)
        base.append(1)
        var tags: [UInt8] = truncated ? [0x64, 3, 12, 0, 0x20] : []
        for value in addresses {
            tags += [0x65, 3, 12, 0, UInt8(value >> 8), UInt8(truncatingIfNeeded: value)]
        }
        return Data(block(base) + block([2, 3, UInt8(4 + tags.count), 0] + tags))
    }

    private func connection(_ io: Channel, data: Data? = nil, id: UInt32 = 21,
                            uuid: String = "test", av: UInt64 = 10, dp: UInt64 = 20) throws -> CECConnection {
        try CECConnection(displayID: id, uuid: uuid, avID: av, dpID: dp, edid: data ?? edid(), channel: io)
    }

    func testDetectionReadsOnlyCapabilitiesAndExistingPlaybackAddress() throws {
        let io = Channel()
        for (mask, source) in [(0x8010, 4), (0x8100, 8), (0x0800, 11)] {
            io.mask = UInt16(mask)
            let link = try connection(io)
            XCTAssertEqual(link.logicalAddress, UInt8(source))
            XCTAssertEqual(link.addressText, "2.0.0.0")
            XCTAssertEqual(link.input, 2)
        }
        let receiver = try connection(io, data: edid([0xa210]))
        XCTAssertEqual(receiver.addressText, "A.2.1.0")
        XCTAssertNil(receiver.input)
        XCTAssertTrue(io.reads.allSatisfy { [.capability, .control, .logicalMask].contains($0) })
        XCTAssertTrue(io.writes.isEmpty)
    }

    func testRefusesMissingAmbiguousMalformedAndCorruptPhysicalAddresses() throws {
        let io = Channel()
        for values: [UInt16] in [[], [0], [0xffff], [0x0001], [0x1020], [0x2201], [0x2000, 0x3000], [0x3000, 0x3000]] {
            XCTAssertThrowsError(try connection(io, data: edid(values))) {
                XCTAssertEqual($0 as? CECError, .address)
            }
        }
        var corrupt = edid()
        corrupt[180] ^= 1
        for data in [corrupt, edid(truncated: true), Data(edid().dropLast())] {
            XCTAssertThrowsError(try connection(io, data: data)) { XCTAssertEqual($0 as? CECError, .edid) }
        }
        XCTAssertTrue(io.reads.isEmpty)
        XCTAssertTrue(io.writes.isEmpty)
    }

    func testDisabledOrUnassignedChannelNeverChangesConfiguration() {
        let io = Channel()
        io.capable = 0
        XCTAssertThrowsError(try connection(io)) { XCTAssertEqual($0 as? CECError, .unsupported) }
        io.capable = 1
        io.control = 0
        XCTAssertThrowsError(try connection(io)) { XCTAssertEqual($0 as? CECError, .inactive) }
        io.control = 1
        for mask: UInt16 in [0, 1, 0x20, 0x8000, 0x0110, 0xffff] {
            io.mask = mask
            XCTAssertThrowsError(try connection(io)) { XCTAssertEqual($0 as? CECError, .source) }
        }
        XCTAssertTrue(io.writes.isEmpty)
    }

    func testVolumeAndMuteSendOnePressThenReleaseToTV() throws {
        let commands: [(CECCommand, UInt8)] = [(.volumeUp, 0x41), (.volumeDown, 0x42), (.toggleMute, 0x43)]
        for (command, key) in commands {
            let io = Channel()
            io.mask = 0x8100
            let link = try connection(io)
            try link.send(command, via: io) { link }
            XCTAssertEqual(io.staged, [[0x80, 0x44, key], [0x80, 0x45]])
            XCTAssertEqual(io.triggers, [[0x82], [0x81]])
            XCTAssertTrue(io.writes.allSatisfy { [0x3003, 0x3004, 0x3020].contains($0.address) })
        }
    }

    func testInputOnlyBroadcastsOneStreamPathWithNoPowerCommand() throws {
        for input in 1...15 {
            let io = Channel()
            io.mask = 0x8800
            let link = try connection(io)
            try link.send(.hdmi(input), via: io) { link }
            XCTAssertEqual(io.staged, [[0xbf, 0x86, UInt8(input << 4), 0]])
            XCTAssertEqual(io.triggers, [[0x83]])
        }
        let io = Channel()
        let link = try connection(io)
        for input in [Int.min, 0, 16, Int.max] {
            XCTAssertThrowsError(try link.send(.hdmi(input), via: io) { link })
        }
        XCTAssertTrue(io.writes.isEmpty)
    }

    func testNoTransmissionOnChangedConnectionOrPlaybackAddress() throws {
        let io = Channel()
        let link = try connection(io)
        for replacement in try [connection(io, id: 22), connection(io, uuid: "other"),
                                connection(io, av: 30), connection(io, dp: 40),
                                connection(io, data: edid(product: 11))] {
            XCTAssertThrowsError(try link.send(.volumeUp, via: io) { replacement }) {
                XCTAssertEqual($0 as? CECError, .changed)
            }
        }
        io.mask = 0x8100
        XCTAssertThrowsError(try link.send(.toggleMute, via: io) { link })
        XCTAssertTrue(io.writes.isEmpty)
    }

    func testChangingPathBetweenStagingAndTriggerStopsBeforeSending() throws {
        let io = Channel()
        let link = try connection(io)
        let replacement = try connection(io, dp: 90)
        XCTAssertThrowsError(try link.send(.volumeUp, via: io) { io.staged.isEmpty ? link : replacement })
        XCTAssertEqual(io.staged.count, 1)
        XCTAssertTrue(io.triggers.isEmpty)
    }

    func testBusyChannelAndUnclearedFlagsCannotReportPriorSuccess() throws {
        let io = Channel()
        let link = try connection(io)
        io.busy = true
        XCTAssertThrowsError(try link.send(.hdmi(3), via: io) { link }) { XCTAssertEqual($0 as? CECError, .busy) }
        XCTAssertTrue(io.writes.isEmpty)
        XCTAssertGreaterThan(io.waits, 0)
        io.busy = false
        io.flags = 0x13
        io.ignoreClear = true
        XCTAssertThrowsError(try link.send(.hdmi(3), via: io) { link }) { XCTAssertEqual($0 as? CECError, .busy) }
        XCTAssertEqual(io.writes, [.clearTransmitFlags])
        XCTAssertEqual(io.writes.first?.bytes, [0xf0])
        io.ignoreClear = false
        try link.send(.hdmi(3), via: io) { link }
        XCTAssertEqual(io.flags, 0x13)
    }

    func testTimeoutAndErrorsStillReleaseWithoutReplayingPress() throws {
        let cases: [(UInt16, CECError)] = [(0, .timeout), (0x20, .rejected), (0x50, .rejected), (0x80, .rejected)]
        for (flags, reason) in cases {
            let io = Channel()
            io.outcomes = [flags, 0x10]
            let link = try connection(io)
            XCTAssertThrowsError(try link.send(.toggleMute, via: io) { link }) {
                XCTAssertEqual($0 as? CECError, reason)
            }
            XCTAssertEqual(io.staged, [[0x40, 0x44, 0x43], [0x40, 0x45]])
        }
        let io = Channel()
        let link = try connection(io)
        io.failStart = true
        XCTAssertThrowsError(try link.send(.volumeDown, via: io) { link }) { XCTAssertEqual($0 as? CECError, .write) }
        XCTAssertEqual(io.triggers, [[0x82], [0x81]])
    }

    func testReleaseFailureIsVisibleAndNeverRedirectedAfterHotPlug() throws {
        let io = Channel()
        let link = try connection(io)
        let other = try connection(io, av: 11)
        XCTAssertThrowsError(try link.send(.volumeDown, via: io) { io.triggers.isEmpty ? link : other }) {
            XCTAssertEqual($0 as? CECError, .release)
        }
        XCTAssertEqual(io.triggers, [[0x82]])
        io.outcomes = [0x10, 0]
        XCTAssertThrowsError(try link.send(.volumeDown, via: io) { link }) { XCTAssertEqual($0 as? CECError, .release) }
    }
}
