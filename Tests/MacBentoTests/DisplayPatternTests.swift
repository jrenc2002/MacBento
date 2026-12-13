/**
 * [INPUT]: 合成桌面快照、内存位图和独立通知中心。用闭包替代全屏窗口。
 * [OUTPUT]: 验证检测图像素、手动切换、唯一目标和显示状态。模拟切走、屏幕变化和关闭时释放资源。
 * [POS]: Diagnostics 的离线用例。不改变屏幕设置，不显示窗口。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import XCTest
@testable import MacBento

final class DisplayPatternTests: XCTestCase {
    private func screen(_ id: UInt32 = 9, _ uuid: String = "office") -> DisplayInfo {
        let mode = DisplayMode(width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, milliHz: 60000)
        return DisplayInfo(id: id, uuid: uuid, name: "工作显示器", builtIn: false, primary: false,
                           current: mode, modes: [mode])
    }

    @MainActor func testOnlyUniqueSelectedIDReachesLiveVerification() {
        let target = screen()
        var checked = 0
        func accepted(_ screens: [DisplayInfo], live: Bool = true) -> Bool {
            DisplayPatternSession.accepts(target, among: screens) { row, current in
                checked += 1
                return live && current.filter { $0.uuid == row.uuid }.count == 1
            }
        }
        XCTAssertFalse(accepted([]))
        XCTAssertFalse(accepted([screen(10)]))
        XCTAssertFalse(accepted([screen(9, "other")]))
        XCTAssertFalse(accepted([screen(9, "other"), target]))
        XCTAssertEqual(checked, 0)
        XCTAssertFalse(accepted([screen(10), target]))
        XCTAssertFalse(accepted([target], live: false))
        XCTAssertTrue(accepted([screen(10, "other"), target]))
        XCTAssertEqual(checked, 3)
    }

    func testKeysWrapAndDoNotAutoRepeat() throws {
        let first = try XCTUnwrap(DisplayPattern.allCases.first)
        let last = try XCTUnwrap(DisplayPattern.allCases.last)
        XCTAssertEqual(first.action(key: 123, repeating: false), .show(last))
        XCTAssertEqual(last.action(key: 124, repeating: false), .show(first))
        XCTAssertEqual(last.action(key: 124, repeating: true), .none)
        XCTAssertEqual(first.action(key: 123, repeating: true), .none)
        XCTAssertEqual(first.action(key: 53, repeating: false), .exit)
        XCTAssertEqual(first.action(key: 1, repeating: false), .none)
    }

    // MARK: - 与检测窗口共用同一条绘制路径
    private func pixels(_ pattern: DisplayPattern, width: Int = 256, height: Int = 64) throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let color = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        try bytes.withUnsafeMutableBytes { raw in
            let context = try XCTUnwrap(CGContext(data: raw.baseAddress, width: width, height: height,
                                                   bitsPerComponent: 8, bytesPerRow: width * 4, space: color,
                                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            pattern.draw(in: context, bounds: CGRect(x: 0, y: 0, width: width, height: height), scale: 1)
        }
        return bytes
    }

    func testSolidPatternsCoverOddSizedCanvasEdgeToEdge() throws {
        let colors: [(DisplayPattern, [UInt8])] = [
            (.black, [0, 0, 0, 255]), (.white, [255, 255, 255, 255]),
            (.red, [255, 0, 0, 255]), (.green, [0, 255, 0, 255]), (.blue, [0, 0, 255, 255])
        ]
        for (pattern, rgba) in colors {
            let bytes = try pixels(pattern, width: 23, height: 17)
            XCTAssertEqual(bytes, Array(Array(repeating: rgba, count: 23 * 17).joined()), pattern.title)
        }
    }

    func testGrayStepsAndGradientAreNeutralAndMonotone() throws {
        for pattern in [DisplayPattern.steps, .gradient] {
            let bytes = try pixels(pattern)
            let values = stride(from: 0, to: 256 * 4, by: 4).map { bytes[$0] }
            XCTAssertEqual(values.sorted(), values)
            XCTAssertLessThanOrEqual(try XCTUnwrap(values.first), 1)
            XCTAssertGreaterThanOrEqual(try XCTUnwrap(values.last), 254)
            for i in stride(from: 0, to: bytes.count, by: 4) {
                guard bytes[i] == bytes[i + 1], bytes[i + 1] == bytes[i + 2], bytes[i + 3] == 255 else {
                    return XCTFail("灰度图应为不透明的中性色")
                }
            }
            if pattern == .steps { XCTAssertEqual(Set(values).count, 16) }
            else { XCTAssertGreaterThan(Set(values).count, 192) }
        }
    }

    func testGridUsesHorizontalAndVerticalLinesOnPortraitAndLandscape() throws {
        for (w, h) in [(160, 90), (90, 160)] {
            let grid = try pixels(.grid, width: w, height: h)
            let row = (0..<w).map { grid[(w * 3 + $0) * 4] }
            let column = (0..<h).map { grid[(w * $0 + 3) * 4] }
            XCTAssertGreaterThan(Set(row).count, 1)
            XCTAssertGreaterThan(Set(column).count, 1)
        }
    }

    @MainActor func testLifecycleClosesExactlyOnceAndReleasesObservers() {
        let center = NotificationCenter()
        var presented: [DisplayPattern] = []
        var closes = 0
        var click: (() -> Void)?
        let session = DisplayPatternSession(center: center) { _, pattern, close in
            presented.append(pattern)
            click = close
            return { closes += 1 }
        }
        XCTAssertTrue(presented.isEmpty)
        session.show(.grid, on: screen())
        center.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
        XCTAssertEqual(closes, 1)
        center.post(name: NSApplication.willResignActiveNotification, object: nil)
        XCTAssertEqual(closes, 1)
        session.show(.red, on: screen())
        center.post(name: NSApplication.willResignActiveNotification, object: nil)
        XCTAssertEqual(closes, 2)
        session.show(.black, on: screen())
        click?()
        session.hide()
        XCTAssertEqual(presented, [.grid, .red, .black])
        XCTAssertEqual(closes, 3)
        session.show(.steps, on: screen())
        center.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        session.show(.blue, on: screen())
        center.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        XCTAssertEqual(closes, 5)
    }

    @MainActor func testFailedPresentationIsReportedAndCanRetry() {
        var requests = 0
        var closes = 0
        let session = DisplayPatternSession(center: NotificationCenter()) { _, _, _ in
            requests += 1
            if requests == 1 { return nil }
            return { closes += 1 }
        }
        session.show(.red, on: screen())
        XCTAssertNotNil(session.warning)
        session.show(.green, on: screen())
        XCTAssertNil(session.warning)
        session.hide()
        XCTAssertEqual(closes, 1)
    }
}
