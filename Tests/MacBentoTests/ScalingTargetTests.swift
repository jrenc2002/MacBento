/**
 * [INPUT]: 合成 DisplayInfo、显示驱动判断和带原生标志的模式。
 * [OUTPUT]: 核对目标资格、过期身份、同型号提示、转向还原和原生尺寸歧义。
 * [POS]: Diagnostics 的离线测试。无需用户桌面、图形驱动或配置权限。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
import IOKit.graphics
@testable import MacBento

final class ScalingTargetTests: XCTestCase {
    private let model = DisplayOverride(vendor: 0x610, product: 0x1234)
    private let native = UInt32(kDisplayModeNativeFlag)

    private func mode(_ width: Int, _ height: Int, density: Int = 1, hz: Int = 60) -> DisplayMode {
        .init(width: width, height: height, pixelWidth: width * density, pixelHeight: height * density,
              milliHz: hz * 1000)
    }

    private func screen(_ id: UInt32 = 1, uuid: String = "A", name: String = "主屏",
                        builtIn: Bool = false) -> DisplayInfo {
        .init(id: id, uuid: uuid, name: name, builtIn: builtIn, primary: id == 1,
              current: mode(2560, 1440, density: 2), modes: [])
    }

    func testNativePixelsIgnoreCurrentLogicalSizeAndOtherScaledModes() throws {
        let target = try XCTUnwrap(ScalingTarget.resolve(screen(), candidates: [(screen(), model)], angle: 180,
            modes: [(mode(1920, 1080, density: 2), native | 1), (mode(3840, 2160, hz: 120), native),
                    (mode(2560, 1440, density: 2), 0)]))
        XCTAssertFalse(target.rotated)
        XCTAssertEqual(target.native, .init(width: 3840, height: 2160))
    }

    func testRotationRestoresPanelAxesWithoutAssumingLandscape() throws {
        for angle in [90.0, 270.0] {
            let target = try XCTUnwrap(ScalingTarget.resolve(screen(), candidates: [(screen(), model)],
                angle: angle, modes: [(mode(1920, 1080), native)]))
            XCTAssertTrue(target.rotated)
            XCTAssertEqual(target.native, .init(width: 1080, height: 1920))
        }
        XCTAssertNil(ScalingTarget.resolve(screen(), candidates: [(screen(), model)], angle: .nan, modes: []))
    }

    func testAmbiguousOrUnmarkedPanelsDoNotInheritCurrentSize() throws {
        let a = mode(3840, 2160)
        let b = mode(4096, 2160)
        let scenarios: [[(DisplayMode, UInt32)]] = [[], [(a, 0)], [(a, native), (b, native)]]
        for modes in scenarios {
            let target = try XCTUnwrap(ScalingTarget.resolve(screen(), candidates: [(screen(), model)],
                angle: 0, modes: modes))
            XCTAssertNil(target.native)
        }
    }

    func testMatchingNamesExcludeSelectedIDAndKeepDistinctDisplays() throws {
        let second = screen(2, uuid: "B", name: "副屏")
        let third = screen(3, uuid: "C", name: "副屏")
        let other = DisplayOverride(vendor: model.vendor, product: 0x4567)
        let target = try XCTUnwrap(ScalingTarget.resolve(screen(), candidates: [
            (screen(), model), (second, model), (second, model), (third, model),
            (screen(4, uuid: "D"), other)
        ], angle: 0, modes: []))
        XCTAssertEqual(target.matchingNames, ["副屏", "副屏"])
    }

    func testReusedIDOrWrongDesktopDoesNotMatchSnapshot() {
        for stale in [screen(2), screen(uuid: "B"), screen(builtIn: true)] {
            XCTAssertNil(ScalingTarget.resolve(screen(), candidates: [(stale, model)], angle: 0, modes: []))
        }
    }

    func testRequiresNativePhysicalConnectionAndKnownIdentity() {
        func accepts(_ item: DisplayOverride, builtIn: Bool = false, virtual: Bool? = false,
                     mirror: Bool = false, path: String? = "IOService:/GPU", driver: Bool = true) -> Bool {
            ScalingTarget.supports(item, builtIn: builtIn, virtual: virtual, mirrored: mirror,
                                   path: path, nativeDriver: { _ in driver })
        }
        XCTAssertTrue(accepts(model))
        XCTAssertTrue(accepts(model, builtIn: true, path: nil))
        XCTAssertFalse(accepts(model, virtual: nil))
        XCTAssertFalse(accepts(model, virtual: true))
        XCTAssertFalse(accepts(model, mirror: true))
        XCTAssertFalse(accepts(model, path: nil))
        XCTAssertFalse(accepts(model, path: "IOService:/com_displaylink_driver/AppleDisplay"))
        XCTAssertFalse(accepts(model, driver: false))
        for invalid: UInt32 in [0, 0xffff, 0x10000, .max] {
            XCTAssertFalse(accepts(.init(vendor: invalid, product: model.product)))
            XCTAssertFalse(accepts(.init(vendor: model.vendor, product: invalid)))
        }
        XCTAssertFalse(accepts(.init(vendor: model.vendor, product: UInt32(kDisplayProductIDGeneric))))
    }
}
