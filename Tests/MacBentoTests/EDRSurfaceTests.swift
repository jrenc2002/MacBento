/**
 * [INPUT]: 使用合成屏幕矩形、模式、连接状态和带相对时间的系统余量样本。
 * [OUTPUT]: 验证检测亮点的几何、目标身份与模式、三秒采样边界和峰值。
 * [POS]: Color 离线检测测试。禁止创建窗口、图层和 Metal 设备。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation
import XCTest
@testable import MacBento

final class EDRSurfaceTests: XCTestCase {
    func testOnlyTheSameAwakeIndependentDesktopIsEligible() {
        let mode = DisplayMode(width: 1920, height: 1080, pixelWidth: 3840, pixelHeight: 2160, milliHz: 60000)
        let changed = DisplayMode(width: 1920, height: 1080, pixelWidth: 3840, pixelHeight: 2160, milliHz: 120000)
        let display = DisplayInfo(id: 5, uuid: "target", name: "测试屏幕", builtIn: false, primary: false,
                                  current: mode, modes: [mode])
        let target = EDRProbeTarget(display)
        func accepts(id: UInt32 = 5, uuid: String? = "target", sample: DisplayMode? = nil,
                     online: Bool = true, active: Bool = true, awake: Bool = true, independent: Bool = true) -> Bool {
            target.accepts(id: id, uuid: uuid, mode: sample ?? mode,
                           online: online, active: active, awake: awake, independent: independent)
        }
        XCTAssertTrue(accepts())
        XCTAssertFalse(accepts(id: 6))
        XCTAssertFalse(accepts(uuid: "replacement"))
        XCTAssertFalse(accepts(uuid: nil))
        XCTAssertFalse(accepts(sample: changed))
        XCTAssertFalse(accepts(online: false))
        XCTAssertFalse(accepts(active: false))
        XCTAssertFalse(accepts(awake: false))
        XCTAssertFalse(accepts(independent: false))
    }

    func testObservedPeakUsesOnlyThreeSecondsOfValidReadings() {
        var readings = EDRProbeReadings()
        XCTAssertEqual(EDRProbeReadings.duration, .seconds(3))
        readings.record(4, elapsed: .milliseconds(-1))
        for value: CGFloat in [0, 0.99, .nan, .infinity] { readings.record(value, elapsed: .zero) }
        XCTAssertNil(readings.current)
        XCTAssertNil(readings.peak)
        readings.record(1, elapsed: .zero)
        XCTAssertEqual(readings.peak, 1)
        readings.record(2.4, elapsed: .seconds(1))
        readings.record(1.7, elapsed: .milliseconds(2999))
        readings.record(8, elapsed: .seconds(3))
        XCTAssertEqual(readings.current, 1.7)
        XCTAssertEqual(readings.peak, 2.4)
    }

    func testPatchUsesTwoPixelsPerSideAcrossScales() throws {
        let bounds = CGRect(x: -1920, y: -350, width: 1920, height: 1080)
        for scale: CGFloat in [1, 1.25, 1.5, 2, 3] {
            let frame = try XCTUnwrap(EDRSurface.patchFrame(in: bounds, scale: scale))
            XCTAssertTrue(bounds.contains(frame))
            XCTAssertEqual(frame.width * scale, 2, accuracy: 1e-8)
            XCTAssertEqual(frame.height * scale, 2, accuracy: 1e-8)
            XCTAssertEqual(frame.minX, bounds.minX + 24)
            XCTAssertEqual(frame.minY, bounds.minY + 24)
        }
    }

    func testTinyScreensStayWithinTheirOwnBounds() throws {
        let bounds = CGRect(x: 400, y: -2, width: 1, height: 1)
        XCTAssertEqual(EDRSurface.patchFrame(in: bounds, scale: 2), bounds)
        XCTAssertNil(EDRSurface.patchFrame(in: bounds, scale: 1))
        let small = CGRect(x: -18, y: 120, width: 11, height: 8)
        let frame = try XCTUnwrap(EDRSurface.patchFrame(in: small, scale: 1.5))
        XCTAssertTrue(small.contains(frame))
        let pixels = (frame.minY - small.minY) * 1.5
        XCTAssertEqual(pixels, pixels.rounded(), accuracy: 1e-8)
    }

    func testInvalidGeometryHasNoPatch() {
        let valid = CGRect(x: 0, y: 0, width: 1200, height: 800)
        for scale: CGFloat in [.nan, .infinity, -.infinity, -1, 0] {
            XCTAssertNil(EDRSurface.patchFrame(in: valid, scale: scale))
        }
        let invalid: [CGRect] = [
            .null, .infinite, .zero,
            CGRect(x: 0, y: 0, width: -2, height: 80),
            CGRect(x: CGFloat.nan, y: 0, width: 80, height: 80),
            CGRect(x: 0, y: 0, width: 80, height: CGFloat.infinity)
        ]
        for frame in invalid { XCTAssertNil(EDRSurface.patchFrame(in: frame, scale: 2)) }
    }
}
