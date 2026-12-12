/**
 * [INPUT]: 使用无效屏幕编号、构造的 DDC/CI 报文和 EDID 字节。
 * [OUTPUT]: 验证设备配对、校验、量程、能力分段、输入源与只读查询。
 * [POS]: Hardware 离线回归。测试不连接显示器，也不写入设置。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import OpenBetterDisplay

final class HardwareTests: XCTestCase {
    func testRemovedPanelBrightnessReportsDisconnect() async throws {
        do {
            _ = try await DisplayHardware.brightness(for: .max)
            XCTFail("不能从已移除的显示器读取亮度。")
        } catch let error as HardwareError {
            XCTAssertEqual(error, .noDevice)
        }
    }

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

    func testManualQueryKeepsUnknownCodesReadOnly() throws {
        XCTAssertNil(DDCFeature(rawValue: 0xDF))
        XCTAssertEqual(DDC.query(0xDF).prefix(3), [0x82, 1, 0xDF])
        var packet: [UInt8] = [0x6E, 0x88, 2, 0, 0xDF, 0, 0, 0, 2, 2]
        packet.append(packet.reduce(0x50, ^))
        let version = try DDC.decodeValue(packet, code: 0xDF)
        XCTAssertEqual(version.current, 0x0202)
        XCTAssertEqual(version.maximum, 0)
        XCTAssertThrowsError(try DDC.decodeValue(packet, code: 0x60))
    }

    func testColorControlsAreOptInAndRequireValidRanges() {
        let colors = DDCFeature.gains + DDCFeature.blackLevels
        XCTAssertEqual(colors.map(\.rawValue), [0x16, 0x18, 0x1A, 0x6C, 0x6E, 0x70])
        XCTAssertEqual(DDCFeature.standard, [.brightness, .contrast, .volume, .mute, .input])
        XCTAssertFalse(DDCFeature.mute.isContinuous)
        XCTAssertFalse(DDCFeature.input.isContinuous)
        for feature in colors {
            XCTAssertTrue(feature.isContinuous)
            var packet: [UInt8] = [0x6E, 0x88, 2, 0, feature.rawValue, 0, 0, 0, 0, 1]
            packet.append(packet.reduce(0x50, ^))
            XCTAssertThrowsError(try DDC.decode(packet, for: feature))
        }
    }

    func testCapabilityFragmentChecksOffsetLengthAndPadding() throws {
        let query = DDCCapabilities.request(offset: 0x0123)
        XCTAssertEqual(query.prefix(4), [0x83, 0xF3, 1, 0x23])
        XCTAssertEqual(query.reduce(0x6E ^ 0x51, ^), 0)
        var bytes: [UInt8] = [0x6E, 0x85, 0xE3, 1, 0x23, 0x28, 0x29]
        bytes.append(bytes.reduce(0x50, ^))
        XCTAssertEqual(try DDCCapabilities.fragment(bytes + [255, 255], offset: 0x0123), [0x28, 0x29])
        XCTAssertThrowsError(try DDCCapabilities.fragment(bytes, offset: 0x0023))
        XCTAssertThrowsError(try DDCCapabilities.fragment(Array(bytes.dropLast()), offset: 0x0123))
        bytes[7] ^= 1
        XCTAssertThrowsError(try DDCCapabilities.fragment(bytes, offset: 0x0123))
    }

    func testCapabilitiesSplitInsideTokens() async throws {
        let source = "(prot(monitor)model(Example Panel)VCP(10 14(01 02)60 (0f 11 12 11 00 7F) 62)MCCS_VER(2.2))"
        let bytes = Array(source.utf8)
        var offsets: [UInt16] = []
        let caps = try await DDCCapabilities.fetch { offset in
            offsets.append(offset)
            return Array(bytes.dropFirst(Int(offset)).prefix(7))
        }
        XCTAssertEqual(offsets.last, UInt16(bytes.count))
        XCTAssertEqual(caps.raw, source)
        XCTAssertEqual(caps.model, "Example Panel")
        XCTAssertEqual(caps.version, "2.2")
        XCTAssertEqual(caps.codes, [0x10, 0x14, 0x60, 0x62])
        XCTAssertEqual(caps.inputs, [0x0F, 0x11, 0x12, 0x7F])
        XCTAssertEqual(DDCInput.name(0x11), "HDMI 1")
        XCTAssertEqual(DDCInput.name(0x7F), "接口 0x7F")
    }

    func testNoGuessedInputsWhenMonitorOmitsSources() throws {
        let caps = try DDCCapabilities(raw: "(cmds(60 11)model(60(03))vcp(02 60))")
        XCTAssertEqual(caps.inputs, [])
        XCTAssertEqual(caps.codes, [2, 0x60])
        XCTAssertThrowsError(try DDCCapabilities(raw: "(vcp(60(01 02))"))
        XCTAssertThrowsError(try DDCCapabilities(raw: ""))
    }

    func testBoundedCapabilitiesFetch() async {
        var count = 0
        do {
            _ = try await DDCCapabilities.fetch { _ in
                count += 1
                return [0x20]
            }
            XCTFail("设备未结束能力声明")
        } catch {
            XCTAssertEqual(count, 128)
        }
    }
}
