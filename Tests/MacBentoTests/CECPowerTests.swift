/**
 * [INPUT]: 合成 HDMI 识别块、内存通道、隔离偏好和通知中心。模拟整机睡眠、唤醒与设备更换。
 * [OUTPUT]: 验证定向帧、设备绑定、独立选择、重复事件、延迟取消和错误停止。
 * [POS]: Hardware 电源联动离线回归。只投递到局部通知中心，不读取实体设备或改变电源状态。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import XCTest
@testable import MacBento

final class CECPowerTests: XCTestCase {
    private final class Channel: CECChannel {
        var sent = [[UInt8]]()
        var flags: UInt16 = 0

        func read(_ register: CECRegister) throws -> UInt16 {
            switch register {
            case .capability, .control: 1
            case .logicalMask: 0x10
            case .transmit: 0
            case .flags: flags
            }
        }

        func write(_ step: CECTransfer) throws {
            switch step {
            case .clearTransmitFlags: flags = 0
            case .stage: break
            case .send(let frame):
                sent.append(frame.bytes)
                flags = 0x10
            }
        }

        func wait() {}
    }

    private func link(_ io: Channel, uuid: String, product: UInt8 = 8, path: UInt8 = 0x20) throws -> CECConnection {
        func block(_ bytes: [UInt8]) -> [UInt8] {
            var data = bytes + [UInt8](repeating: 0, count: 127 - bytes.count)
            data.append(0 &- data.reduce(0, &+))
            return data
        }
        var base: [UInt8] = [0, 255, 255, 255, 255, 255, 255, 0, 0x42, 0x12, product]
        base += [UInt8](repeating: 0, count: 126 - base.count)
        base.append(1)
        let edid = Data(block(base) + block([2, 3, 10, 0, 0x65, 3, 12, 0, path, 0]))
        return try CECConnection(displayID: 2, uuid: uuid, avID: 10, dpID: 20, edid: edid, channel: io)
    }

    func testEachPowerRequestSendsOneFrameAddressedToTV() throws {
        for source: UInt8 in [4, 8, 11] {
            XCTAssertEqual(try CECFrame.sequence(.power(.wake), from: source).map(\.bytes), [[source << 4, 4]])
            XCTAssertEqual(try CECFrame.sequence(.power(.standby), from: source).map(\.bytes), [[source << 4, 54]])
        }
        let io = Channel()
        let current = try link(io, uuid: UUID().uuidString)
        try current.send(.power(.standby), via: io) { current }
        try current.send(.power(.wake), via: io) { current }
        XCTAssertEqual(io.sent, [[0x40, 0x36], [0x40, 0x04]])
    }

    func testIdentityChecksFullEDIDAndRejectsReceivers() throws {
        let io = Channel()
        let uuid = UUID().uuidString
        let current = try link(io, uuid: uuid)
        let target = try XCTUnwrap(current.powerTarget)
        XCTAssertEqual(target.digest.count, 32)
        XCTAssertNoThrow(try target.verify(current, displayID: 2))
        XCTAssertThrowsError(try target.verify(current, displayID: 3))
        XCTAssertNil(try link(io, uuid: uuid, path: 0x21).powerTarget)
        for replacement in try [link(io, uuid: UUID().uuidString), link(io, uuid: uuid, product: 9),
                                link(io, uuid: uuid, path: 0x30)] {
            XCTAssertThrowsError(try target.verify(replacement, displayID: 2))
            XCTAssertThrowsError(try current.send(.power(.standby), via: io) { replacement })
        }
        var checks = 0
        XCTAssertThrowsError(try current.send(.power(.standby), via: io) {
            checks += 1
            guard checks == 1 else { throw CECError.expired }
            return current
        })
        XCTAssertThrowsError(try current.send(.power(.standby), via: io,
                                              beforePowerTrigger: { throw CECError.expired },
                                              recheck: { current })) { error in
            XCTAssertEqual(error as? CECError, .expired)
        }
        XCTAssertTrue(io.sent.isEmpty)
    }

    @MainActor private final class Probe {
        let suite = "MacBentoTests.CEC." + UUID().uuidString
        lazy var defaults = UserDefaults(suiteName: suite)!
        let center = NotificationCenter()
        let target = CECPowerTarget(uuid: UUID().uuidString, digest: Data(repeating: 1, count: 32))
        var sent: [CECPower] = []
        var enumerated = 0
        var fail = false
        lazy var displays = [screen(2, uuid: target.uuid)]
        var settle: () async throws -> Void = {}

        func screen(_ id: UInt32, uuid: String) -> DisplayInfo {
            let mode = DisplayMode(width: 1280, height: 720, pixelWidth: 1280, pixelHeight: 720, milliHz: 60000)
            return DisplayInfo(id: id, uuid: uuid, name: "电视", builtIn: false, primary: false,
                               current: mode, modes: [mode])
        }

        lazy var session: CECPowerSession = make()

        func make() -> CECPowerSession {
            let io = CECPowerIO(center: center, desktops: { [unowned self] in
                enumerated += 1
                return displays
            }, standby: { [unowned self] id, expected in
                XCTAssertEqual(id, 2)
                XCTAssertEqual(expected, target)
                if fail { throw CECError.inactive }
                sent.append(.standby)
            }, settle: { [unowned self] in try await settle() }, wake: { [unowned self] id, expected in
                XCTAssertEqual(id, 2)
                XCTAssertEqual(expected, target)
                if fail { throw CECError.timeout }
                sent.append(.wake)
            })
            return CECPowerSession(defaults: defaults, io: io)
        }

        func enable(_ actions: [CECPower] = [.wake, .standby]) throws {
            for action in actions { try session.set(true, action: action, target: target, name: "电视") }
        }

        func sleep() { center.post(name: NSWorkspace.willSleepNotification, object: nil) }
        func wake() { center.post(name: NSWorkspace.didWakeNotification, object: nil) }
        func clean() {
            session.shutdown()
            defaults.removePersistentDomain(forName: suite)
        }
    }

    @MainActor func testOptInReopensWithoutSendingAndLastRemovalReleasesObservers() async throws {
        let p = Probe()
        defer { p.clean() }
        XCTAssertFalse(p.session.listening)
        XCTAssertFalse(CECPowerSession.needsLaunch(in: p.defaults))
        p.sleep()
        p.wake()
        XCTAssertEqual(p.enumerated, 0)
        try p.enable()
        XCTAssertTrue(p.session.listening)
        XCTAssertTrue(CECPowerSession.needsLaunch(in: p.defaults))
        p.session.shutdown()
        XCTAssertFalse(p.session.listening)
        p.session = p.make()
        XCTAssertTrue(p.session.listening)
        XCTAssertEqual(p.session.rules.first?.actions, [.wake, .standby])
        XCTAssertEqual(p.enumerated, 0)
        XCTAssertTrue(p.sent.isEmpty)
        p.session.remove(try XCTUnwrap(p.session.rules.first))
        XCTAssertFalse(p.session.listening)
        XCTAssertFalse(CECPowerSession.needsLaunch(in: p.defaults))
        p.sleep()
        p.wake()
        XCTAssertEqual(p.enumerated, 0)
    }

    @MainActor func testIndependentDirectionsIgnoreDisplaySleepAndDuplicateNotifications() async throws {
        for directions in [[CECPower.standby], [.wake], [.standby, .wake]] {
            let p = Probe()
            defer { p.clean() }
            try p.enable(directions)
            p.center.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
            p.center.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
            p.wake()
            XCTAssertEqual(p.enumerated, 0)
            p.sleep()
            p.sleep()
            p.wake()
            p.wake()
            await p.session.wakeTask?.value
            XCTAssertEqual(p.sent, directions)
        }
    }

    @MainActor func testStopOnAmbiguousDesktopChannelFailureOrMissingDisplay() async throws {
        let p = Probe()
        defer { p.clean() }
        try p.enable()
        let original = p.displays
        for screens in [[], original + original, [p.screen(3, uuid: UUID().uuidString)]] {
            p.displays = screens
            p.sleep()
            p.displays = original
            p.wake()
            await p.session.wakeTask?.value
            XCTAssertTrue(p.sent.isEmpty)
            XCTAssertNotNil(p.session.status)
        }
        p.fail = true
        p.sleep()
        p.fail = false
        p.wake()
        await p.session.wakeTask?.value
        XCTAssertTrue(p.sent.isEmpty)
        XCTAssertTrue(p.session.status?.contains(CECError.inactive.rawValue) == true)
    }

    @MainActor func testChangesCannotRedirectWakeToAnotherAuthorizedTV() async throws {
        let p = Probe()
        defer { p.clean() }
        try p.enable([.wake])
        let other = CECPowerTarget(uuid: UUID().uuidString, digest: p.target.digest)
        try p.session.set(true, action: .wake, target: other, name: "客厅")
        let mismatch = CECPowerTarget(uuid: p.target.uuid, digest: Data(repeating: 3, count: 32))
        XCTAssertThrowsError(try p.session.set(true, action: .standby, target: mismatch, name: "客厅"))
        p.sleep()
        p.displays = [p.screen(3, uuid: other.uuid)]
        p.wake()
        await p.session.wakeTask?.value
        XCTAssertTrue(p.sent.isEmpty)
        XCTAssertTrue(p.session.status?.contains(CECError.changed.rawValue) == true)
    }

    @MainActor func testDisablingDuringWakeCancelsPendingCommand() async throws {
        let p = Probe()
        defer { p.clean() }
        try p.enable([.wake])
        p.sleep()
        p.wake()
        let task = try XCTUnwrap(p.session.wakeTask)
        try p.session.set(false, action: .wake, target: p.target, name: "电视")
        await task.value
        XCTAssertTrue(task.isCancelled)
        XCTAssertFalse(p.session.listening)
        XCTAssertTrue(p.sent.isEmpty)
    }
}
