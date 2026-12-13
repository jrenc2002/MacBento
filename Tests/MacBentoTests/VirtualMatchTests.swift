/**
 * [INPUT]: 合成面板标志、直连清单、桌面方向和用户填写的最简比例。
 * [OUTPUT]: 验证按原生尺寸匹配、摄像头下方区域、竖屏、自定比例的边界与可选关联。
 * [POS]: 虚拟屏创建页的离线测试。不会注册桌面或写偏好。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import IOKit.graphics
import XCTest
@testable import MacBento

final class VirtualMatchTests: XCTestCase {
    private func screen(_ uuid: String, _ w: Int, _ h: Int, builtIn: Bool = false,
                        conflict: Bool = false) -> DisplayInfo {
        var reference = ScaleReference()
        let current = DisplayMode(width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, milliHz: 60000)
        let native = DisplayMode(width: w, height: h, pixelWidth: w, pixelHeight: h, milliHz: 60000)
        reference.record(native, flags: UInt32(kDisplayModeNativeFlag))
        if conflict { reference.record(current, flags: UInt32(kDisplayModeNativeFlag)) }
        return DisplayInfo(id: 1, uuid: uuid, name: "显示器", builtIn: builtIn, primary: false,
                           current: current, modes: [current, native], scaleReference: reference)
    }

    func testMatchNativePortraitInsteadOfCurrentMode() throws {
        let v = screen("V", 2160, 3840)
        let candidates = VirtualMatch.options([v], physical: ["V":"竖屏"])
        XCTAssertEqual(candidates.count, 1)
        let entry = try XCTUnwrap(candidates.first)
        let mode = try XCTUnwrap(entry.mode(hiDPI: true))
        XCTAssertEqual(mode.width, 1080)
        XCTAssertEqual(mode.height, 1920)
        XCTAssertEqual(entry.mode(hiDPI: false)?.width, 2160)
        var profile = VirtualProfile(id: 1, name: "留名", refreshRate: 59.94)
        profile.customModes = [.init(width: 1280, height: 720, refreshRate: 120)]
        profile.link.members["old"] = "保留"
        var draft = VirtualDraft(profile)
        draft.apply(mode, associate: nil)
        XCTAssertEqual(draft.preview.name, "留名")
        XCTAssertEqual(draft.preview.link, profile.link)
        XCTAssertEqual(draft.preview.customModes.first?.height, 1280)
        XCTAssertEqual(draft.preview.refreshRate, 59.94)
        draft.apply(mode, associate: entry)
        XCTAssertEqual(draft.preview.link.members, ["V":"竖屏","old":"保留"])
    }

    func testExcludeUnknownAmbiguousAndVirtualSources() {
        let duplicate = screen("A", 1920,1080)
        let sources = [duplicate, duplicate, screen("B",1920,1080,conflict:true),screen("C",3840,2160)]
        XCTAssertTrue(VirtualMatch.options(sources, physical: ["A":"重复","B":"冲突"]).isEmpty)
    }

    func testCameraChoiceOnlyForKnownBuiltInPanel() {
        let devices = ["A":"内屏"]
        let full = screen("A", 2880, 1864, builtIn: true)
        let options = VirtualMatch.options([full], physical: devices)
        XCTAssertEqual(options.count, 2)
        XCTAssertEqual(Set(options.map(\.id)).count, 2)
        XCTAssertEqual(options.map { $0.mode(hiDPI:true)?.height }, [932,900])
        let other = screen("A", 2880, 1864)
        XCTAssertEqual(VirtualMatch.options([other], physical:devices).count, 1)
    }

    func testCustomShapeUsesNearestExactMultipleWithoutStretching() throws {
        let a = try XCTUnwrap(VirtualMatch.custom(width: 32, height: 18, longEdge: 1921, hiDPI:true))
        XCTAssertEqual(a.width, 1920)
        XCTAssertEqual(a.height, 1080)
        XCTAssertEqual(VirtualMatch.custom(width: 10, height: 16, longEdge: 1440, hiDPI: true)?.width, 900)
        for w in [0,-5,Int.max,16385] {
            XCTAssertNil(VirtualMatch.custom(width:w,height:10,longEdge:1440,hiDPI:true))
        }
        XCTAssertNil(VirtualMatch.custom(width:1000,height:1,longEdge:1440,hiDPI:true))
        XCTAssertNil(VirtualMatch.custom(width:1,height:1,longEdge:9000,hiDPI:true))
        XCTAssertNotNil(VirtualMatch.custom(width:1,height:1,longEdge:9000,hiDPI:false))
        XCTAssertNil(VirtualMatch.custom(width:8317,height:8237,longEdge:8192,hiDPI:true))
    }
}
