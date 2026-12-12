/**
 * [INPUT]: 合成顶排按键位域、修饰键和隔离的授权、订阅与偏好环境。
 * [OUTPUT]: 验证事件范围、单次静音、长按、录入避让、冷热启动、失权、系统中断、关闭与撤回排队动作。
 * [POS]: 只驱动事件解码与模拟订阅。不安装事件源，不发真实按键，不修改显示或音频设备。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import Combine
import IOKit.hidsystem
import XCTest
@testable import MacBento

final class MediaKeyTests: XCTestCase {
    private let subtype = Int(NX_SUBTYPE_AUX_CONTROL_BUTTONS)
    private let all = MediaKeyOptions(brightness: .hardware, audio: true)

    private func key(_ code: Int32, up: Bool = false, repeated: Bool = false) -> Int {
        let state = Int(up ? NX_KEYUP : NX_KEYDOWN)
        return Int(code) << 16 | state << 8 | (repeated ? 1 : 0)
    }

    @MainActor func testEventMaskContainsOnlySystemEvents() {
        XCTAssertEqual(MediaKeyTap.mask, 1 << NSEvent.EventType.systemDefined.rawValue)
        XCTAssertEqual(MediaKeyTap.mask & NSEvent.EventTypeMask.keyDown.rawValue, 0)
        XCTAssertEqual(MediaKeyTap.mask & NSEvent.EventTypeMask.keyUp.rawValue, 0)
    }

    @MainActor func testSystemPacketRoundTripDecodesWithoutPostingAnEvent() throws {
        _ = NSApplication.shared
        let packet = try XCTUnwrap(NSEvent.otherEvent(with: .systemDefined, location: .zero,
            modifierFlags: [.option, .shift], timestamp: 0, windowNumber: 0, context: nil,
            subtype: Int16(subtype), data1: key(NX_KEYTYPE_BRIGHTNESS_DOWN), data2: -1))
        let event = try XCTUnwrap(packet.cgEvent)
        XCTAssertEqual(event.type.rawValue, UInt32(NSEvent.EventType.systemDefined.rawValue))
        let native = try XCTUnwrap(NSEvent(cgEvent: event))
        var sequence = MediaKeySequence()
        let result = sequence.receive(subtype: Int(native.subtype.rawValue), data: native.data1,
                                      flags: native.modifierFlags, options: all, recording: false)
        XCTAssertEqual(result, .send(.fineBacklightDown))
    }

    func testBrightnessMethodsAndFineActions() {
        let methods: [(MediaKeyOptions.Brightness, ShortcutAction, ShortcutAction)] = [
            (.hardware, .backlightUp, .fineBacklightDown),
            (.software, .brighter, .fineDimmer),
            (.combined, .combinedUp, .fineCombinedDown)
        ]
        for (method, up, down) in methods {
            let options = MediaKeyOptions(brightness: method)
            XCTAssertEqual(options.action(NX_KEYTYPE_BRIGHTNESS_UP, flags: [.function]), up)
            XCTAssertEqual(options.action(NX_KEYTYPE_BRIGHTNESS_DOWN, flags: [.option, .shift]), down)
            XCTAssertNil(options.action(NX_KEYTYPE_SOUND_UP, flags: []))
        }
        let audio = MediaKeyOptions(audio: true)
        XCTAssertNil(audio.action(NX_KEYTYPE_BRIGHTNESS_UP, flags: []))
        XCTAssertEqual(audio.action(NX_KEYTYPE_SOUND_DOWN, flags: [.option, .shift]), .fineVolumeDown)
        XCTAssertEqual(audio.action(NX_KEYTYPE_SOUND_UP, flags: [.capsLock]), .volumeUp)
        XCTAssertNil(audio.action(NX_KEYTYPE_MUTE, flags: [.option, .shift]))
    }

    func testPassesUnrelatedAndModifiedEventsToSystem() {
        var sequence = MediaKeySequence()
        for flags: NSEvent.ModifierFlags in [.option, .command, .shift, .control, [.option, .shift, .command]] {
            XCTAssertEqual(sequence.receive(subtype: subtype, data: key(NX_KEYTYPE_SOUND_UP), flags: flags,
                                            options: all, recording: false), .pass)
        }
        for packet in [key(NX_KEYTYPE_PLAY), key(NX_KEYTYPE_SOUND_UP, up: true),
                       key(NX_KEYTYPE_BRIGHTNESS_UP, repeated: true), 0x0200ff] {
            XCTAssertEqual(sequence.receive(subtype: subtype, data: packet, flags: [],
                                            options: all, recording: false), .pass)
        }
        XCTAssertEqual(sequence.receive(subtype: 0, data: key(NX_KEYTYPE_MUTE), flags: [],
                                        options: all, recording: false), .pass)
    }

    func testRepeatsPreserveOriginalActionAndMuteFiresOnlyOnce() {
        var sequence = MediaKeySequence()
        func input(_ data: Int, _ flags: NSEvent.ModifierFlags = [], recording: Bool = false) -> MediaKeySequence.Result {
            sequence.receive(subtype: subtype, data: data, flags: flags, options: all, recording: recording)
        }
        XCTAssertEqual(input(key(NX_KEYTYPE_MUTE)), .send(.mute))
        XCTAssertEqual(input(key(NX_KEYTYPE_MUTE, repeated: true)), .consume)
        XCTAssertEqual(input(key(NX_KEYTYPE_MUTE, up: true)), .consume)
        XCTAssertEqual(input(key(NX_KEYTYPE_SOUND_DOWN), [.shift, .option]), .send(.fineVolumeDown))
        XCTAssertEqual(input(key(NX_KEYTYPE_SOUND_DOWN, repeated: true)), .send(.fineVolumeDown))
        XCTAssertEqual(input(key(NX_KEYTYPE_SOUND_DOWN, repeated: true), recording: true), .consume)
        XCTAssertEqual(input(key(NX_KEYTYPE_SOUND_DOWN, up: true), recording: true), .consume)
        XCTAssertEqual(input(key(NX_KEYTYPE_SOUND_DOWN), recording: true), .pass)
        XCTAssertEqual(input(key(NX_KEYTYPE_SOUND_DOWN, repeated: true)), .pass)
    }

    @MainActor private final class Probe {
        let suite = "MacBento.MediaKeys." + UUID().uuidString
        lazy var defaults = UserDefaults(suiteName: suite)!
        var allowed = false
        var available = true
        var checks = 0
        var installs = 0
        var releases = 0
        var sent: [ShortcutAction] = []

        func start() -> MediaKeys {
            let model = MediaKeys(defaults: defaults, trusted: { [self] in
                checks += 1
                return allowed
            }, install: { [self] in
                installs += 1
                guard available else { return nil }
                return AnyCancellable { [self] in releases += 1 }
            })
            model.start { [self] in sent.append($0) }
            return model
        }

        func clean() { defaults.removePersistentDomain(forName: suite) }
    }

    @MainActor func testOffByDefaultAndAccessIsCheckedOnlyWhenRequested() {
        let p = Probe()
        defer { p.clean() }
        let model = p.start()
        XCTAssertEqual(model.status, .off)
        XCTAssertEqual(p.checks, 0)
        XCTAssertFalse(Workspace.needsLaunch(menuOnly: true, defaults: p.defaults))
        model.configure(all)
        XCTAssertEqual(model.status, .permission)
        XCTAssertEqual(p.installs, 0)
        XCTAssertTrue(Workspace.needsLaunch(menuOnly: true, defaults: p.defaults))
        p.allowed = true
        model.refresh()
        model.configure(.init(audio: true))
        XCTAssertEqual(model.status, .listening)
        XCTAssertEqual(p.installs, 1)
        model.configure(.init())
        XCTAssertEqual(p.releases, 1)
        XCTAssertFalse(Workspace.needsLaunch(menuOnly: true, defaults: p.defaults))
    }

    @MainActor func testInstallFailureRetryAndInterruptedSessionKeepSavedChoices() {
        let p = Probe()
        defer { p.clean() }
        p.allowed = true
        p.available = false
        all.save(p.defaults)
        let model = p.start()
        XCTAssertEqual(model.status, .unavailable)
        p.available = true
        model.refresh()
        XCTAssertEqual(model.status, .listening)
        model.interrupt()
        XCTAssertEqual(p.releases, 1)
        XCTAssertEqual(model.status, .interrupted)
        XCTAssertFalse(model.consume(subtype: subtype, data: key(NX_KEYTYPE_MUTE), flags: [], recording: false))
        model.refresh()
        p.allowed = false
        model.refresh()
        XCTAssertEqual(model.status, .permission)
        XCTAssertEqual(p.releases, 2)
        model.shutdown()
        XCTAssertEqual(MediaKeyOptions.load(p.defaults), all)
    }

    @MainActor func testClosingOrReconfiguringCancelsPendingAdjustments() async {
        let p = Probe()
        defer { p.clean() }
        p.allowed = true
        let model = p.start()
        model.configure(all)
        func press() -> Bool {
            model.consume(subtype: subtype, data: key(NX_KEYTYPE_BRIGHTNESS_DOWN), flags: [], recording: false)
        }
        XCTAssertTrue(press())
        model.configure(.init(brightness: .software))
        XCTAssertTrue(press())
        await withCheckedContinuation { c in DispatchQueue.main.async { c.resume() } }
        XCTAssertEqual(p.sent, [.dimmer])
        XCTAssertTrue(press())
        model.shutdown()
        await withCheckedContinuation { c in DispatchQueue.main.async { c.resume() } }
        XCTAssertEqual(p.sent, [.dimmer])
        XCTAssertFalse(press())
    }
}
