/**
 * [INPUT]: 合成桌面、局部矩形、屏幕授权与单帧读取回调。内存生成的二维码代替屏幕图像。
 * [OUTPUT]: 验证局部坐标、采集预算、换屏、取消、互斥、权限与 Vision 直接读取选区图像。
 * [POS]: Capture 和 TextScan 的离线边界测试。不调用屏幕权限、系统截屏、文件或剪贴板。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import ScreenCaptureKit
import XCTest
@testable import MacBento

final class ScreenTextTests: XCTestCase {
    private let main = CaptureDisplay(id: 1, uuid: "A", name: "内建",
                                     frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                     primary: true, mirrored: false)
    private let side = CaptureDisplay(id: 2, uuid: "B", name: "外接",
                                     frame: CGRect(x: -1920, y: -300, width: 1920, height: 1080),
                                     primary: false, mirrored: false)
    private let area = CGRect(x: -1860, y: -230, width: 400, height: 220)

    func testSecondaryScreenUsesLocalPointsAndNativePixels() throws {
        let region = try ScreenRegion(area: area, displays: [main, side])
        XCTAssertEqual(region.display, side)
        let config = try region.configuration(scale: 2)
        XCTAssertEqual(config.sourceRect, CGRect(x: 60, y: 70, width: 400, height: 220))
        XCTAssertEqual(config.width, 800)
        XCTAssertEqual(config.height, 440)
        XCTAssertFalse(config.showsCursor)
        XCTAssertFalse(config.capturesAudio)
        for unsupported in [CGFloat.zero, -1, .nan, .infinity] {
            XCTAssertThrowsError(try region.configuration(scale: unsupported))
        }
    }

    func testOutputLimitsApplyBeforeImageAllocation() throws {
        let region = try ScreenRegion(area: side.frame, displays: [side])
        let wide = try region.configuration(scale: 5)
        XCTAssertEqual(wide.width, 4096)
        XCTAssertEqual(wide.height, 2304)
        let square = try ScreenRegion(area: CGRect(x: 50, y: 50, width: 840, height: 840), displays: [main])
        let large = try square.configuration(scale: 5)
        XCTAssertEqual(large.width, large.height)
        XCTAssertLessThanOrEqual(large.width * large.height, 10_000_000)
        XCTAssertGreaterThan(large.width, 3100)
    }

    func testRejectsCrossingScreensTinySelectionsAndAmbiguousIdentity() {
        for rect in [CGRect(x: -20, y: 10, width: 60, height: 100),
                     CGRect(x: 10, y: 10, width: 15, height: 90),
                     CGRect(x: 10, y: 10, width: 100.5, height: 90), .zero] {
            XCTAssertThrowsError(try ScreenRegion(area: rect, displays: [side, main]))
        }
        XCTAssertThrowsError(try ScreenRegion(area: area, displays: [side, side]))
        XCTAssertThrowsError(try ScreenRegion(area: area, displays: []))
    }

    @MainActor func testDenialAndSelectionCancellationSkipCapture() async throws {
        XCTAssertNil(CaptureController.controlWindow)
        var calls = 0
        for allowed in [false, true] {
            let io = ScreenRegionIO(authorize: { allowed }, displays: { [self.main] }, choose: { _ in
                calls += 1
                return nil
            }, read: { _ in
                XCTFail()
                throw ScreenRegion.Issue.capture
            })
            do {
                _ = try await CaptureController.shared.scanRegion(using: io)
                XCTFail()
            } catch {
                if allowed { XCTAssertTrue(error is CancellationError) }
                else { XCTAssertEqual(error as? ScreenRegion.Issue, .permission) }
            }
        }
        XCTAssertEqual(calls, 1)
    }

    @MainActor func testDisplayChangeBeforeAndAfterReadingRejectsFrame() async throws {
        let sample = try QRCodeImage("MacBento").image
        for duringRead in [false, true] {
            var screens = [side]
            var read = false
            let io = ScreenRegionIO(authorize: { true }, displays: { screens }, choose: { _ in
                if !duringRead { screens.removeAll() }
                return self.area
            }, read: { _ in
                read = true
                screens.removeAll()
                return sample
            })
            do {
                _ = try await CaptureController.shared.scanRegion(using: io)
                XCTFail()
            } catch { XCTAssertEqual(error as? ScreenRegion.Issue, .changed) }
            XCTAssertEqual(read, duringRead)
        }
    }

    @MainActor func testCancellationSkipsPermissionOrDiscardsLateFrame() async throws {
        let sample = try QRCodeImage("MacBento").image
        for cancelEarly in [true, false] {
            var authorizations = 0
            let io = ScreenRegionIO(authorize: {
                authorizations += 1
                return true
            }, displays: { [self.side] }, choose: { _ in self.area }, read: { _ in
                withUnsafeCurrentTask { $0?.cancel() }
                return sample
            })
            let task = Task {
                if cancelEarly { withUnsafeCurrentTask { $0?.cancel() } }
                return try await CaptureController.shared.scanRegion(using: io)
            }
            do {
                _ = try await task.value
                XCTFail()
            } catch { XCTAssertTrue(error is CancellationError) }
            XCTAssertEqual(authorizations, cancelEarly ? 0 : 1)
        }
    }

    @MainActor func testSingleInMemoryFrameExcludesConcurrentSelectionAndFeedsVision() async throws {
        let sample = try QRCodeImage("MacBento 20").image
        let controller = CaptureController.shared
        let nested = ScreenRegionIO(authorize: { XCTFail(); return false }, displays: { [] },
                                    choose: { _ in nil }, read: { _ in throw ScreenRegion.Issue.capture })
        let io = ScreenRegionIO(authorize: { true }, displays: { [self.side] }, choose: { _ in self.area },
                                read: { region in
            XCTAssertEqual(region.display, self.side)
            do {
                _ = try await controller.scanRegion(using: nested)
                XCTFail()
            } catch { XCTAssertEqual(error as? ScreenRegion.Issue, .busy) }
            return sample
        })
        let result = try await controller.scanRegion(using: io)
        let source = TextScanSource.screen(result)
        XCTAssertTrue(try source.decodedImage() === sample)
        let decoded = try await TextScanner().readQRCodes(source)
        XCTAssertEqual(decoded, ["MacBento 20"])
        XCTAssertNil(controller.action)
    }
}
