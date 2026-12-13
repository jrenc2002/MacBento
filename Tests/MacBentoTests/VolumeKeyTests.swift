/**
 * [INPUT]: 合成桌面、焦点、指针、输出名称与可重入的读写队列。
 * [OUTPUT]: 验证默认路径、选屏的唯一性、音量合并、静音顺序和换屏中止。
 * [POS]: 模拟声音快捷键。仅访问临时偏好，不访问用户声音设备或键盘。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class VolumeKeyTests: XCTestCase {
    private func screen(_ id: UInt32, name: String = "Studio", uuid: String? = nil) -> DisplayInfo {
        let mode = DisplayMode(width: 1280, height: 720, pixelWidth: 1280, pixelHeight: 720, milliHz: 60_000)
        return DisplayInfo(id: id, uuid: uuid ?? String(id), name: name, builtIn: id == 1, primary: id == 2,
                           current: mode, modes: [mode])
    }

    private func bounds(_ id: UInt32) -> CGRect {
        .init(x: Int(id) * 100, y: 0, width: 100, height: 80)
    }

    func testDefaultDoesNotInspectDisplaysOrOutputName() throws {
        let name = "MacBento.VolumeKeyTests." + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { prefs.removePersistentDomain(forName: name) }
        XCTAssertEqual(VolumeTarget.load(prefs), .output)
        prefs.set("invalid", forKey: VolumeTarget.key)
        XCTAssertEqual(VolumeTarget.load(prefs), .output)
        prefs.set(VolumeTarget.main.rawValue, forKey: VolumeTarget.key)
        XCTAssertEqual(VolumeTarget.load(prefs), .main)
        func pointer() -> UInt32? { XCTFail(); return nil }
        XCTAssertNil(VolumeTarget.output.display(screens: [screen(2)], pointer: pointer(),
                                                 focus: { XCTFail(); return nil }, bounds: bounds,
                                                 output: { XCTFail(); return nil }))
    }

    func testMatchingRejectsDuplicateNamesAndIdentities() {
        func match(_ screens: [DisplayInfo], _ name: String?) -> UInt32? {
            VolumeTarget.matching.display(screens: screens, pointer: nil, focus: { XCTFail(); return nil },
                                          bounds: bounds, output: { name })?.id
        }
        let external = screen(2)
        XCTAssertEqual(match([external], " stuDio\n"), 2)
        XCTAssertNil(match([external], "Studio X"))
        XCTAssertNil(match([external], nil))
        XCTAssertNil(match([external, screen(3)], "STUDIO"))
        XCTAssertNil(match([external, screen(3, name: "Other", uuid: external.uuid)], "Studio"))
        XCTAssertNil(match([screen(1)], "Studio"))
    }

    func testSpatialTargetsDoNotJumpFromInternalDisplayToExternal() {
        let screens = [screen(1, name: "Mac"), screen(2)]
        func select(_ target: VolumeTarget, pointer: UInt32?, frame: CGRect?) -> UInt32? {
            target.display(screens: screens, pointer: pointer, focus: {
                XCTAssertEqual(target, .focus)
                return frame
            }, bounds: bounds, output: { XCTFail(); return nil })?.id
        }
        XCTAssertEqual(select(.main, pointer: 1, frame: nil), 2)
        XCTAssertNil(select(.pointer, pointer: 1, frame: nil))
        XCTAssertEqual(select(.pointer, pointer: 2, frame: nil), 2)
        XCTAssertNil(select(.focus, pointer: 2, frame: nil))
        XCTAssertNil(select(.focus, pointer: 2, frame: bounds(1)))
        XCTAssertEqual(select(.focus, pointer: 1, frame: bounds(2)), 2)
    }

    @MainActor func testAdjacentStepsOnlyCombineBetweenMuteCommands() async throws {
        let keys = VolumeKeys()
        let display = screen(2)
        var commands = [MonitorAudio](), updates = [DDCFeature]()
        let result = DDCReading(current: 1, maximum: 10)
        try await keys.submit(.volume([0.2]), to: display) { action in
            commands.append(action)
            if commands.count == 1 {
                for step in [MonitorAudio.volume([0.1]), .volume([-0.02]), .toggleMute, .volume([0.1])] {
                    try await keys.submit(step, to: display, perform: { _ in XCTFail(); return result },
                                          report: { _, _ in XCTFail() })
                }
            }
            return result
        } report: { updates.append($0); XCTAssertEqual($1, result) }
        XCTAssertEqual(commands, [.volume([0.2]), .volume([0.1, -0.02]), .toggleMute, .volume([0.1])])
        XCTAssertEqual(updates, [.volume, .volume, .mute, .volume])
    }

    @MainActor func testReplacementAndFailureDiscardWaitingSteps() async throws {
        let keys = VolumeKeys()
        let display = screen(2)
        let result = DDCReading(current: 1, maximum: 10)
        do {
            try await keys.submit(.toggleMute, to: display) { _ in
                do {
                    try await keys.submit(.toggleMute, to: self.screen(4, uuid: display.uuid),
                                          perform: { _ in XCTFail(); return result }, report: { _, _ in XCTFail() })
                    XCTFail()
                } catch { XCTAssertEqual(error as? HardwareError, .noDevice) }
                try await keys.submit(.toggleMute, to: display, perform: { _ in XCTFail(); return result },
                                      report: { _, _ in XCTFail() })
                throw HardwareError.noReply
            } report: { _, _ in XCTFail() }
            XCTFail()
        } catch { XCTAssertEqual(error as? HardwareError, .noReply) }
        try await keys.submit(.volume([0.01]), to: display) {
            XCTAssertEqual($0, .volume([0.01]))
            return result
        } report: { feature, _ in XCTAssertEqual(feature, .volume) }
    }
}
