/**
 * [INPUT]: 合成桌面提供尺寸、镜像和热插拔。内存闭包代替识别浮窗。
 * [OUTPUT]: 验证网格与边缘优先级、缩放换算、草稿落点、身份复核和识别结束时的释放。
 * [POS]: 排列页的离线测试。不打开窗口，不读写真实屏幕。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class LayoutGuideTests: XCTestCase {
    private var pair: LayoutDraft {
        LayoutDraft(screens: [
            LayoutScreen(id: 5, uuid: "A", name: "主屏", frame: CGRect(x: 0, y: 0, width: 1600, height: 1000)),
            LayoutScreen(id: 9, uuid: "B", name: "笔记本", frame: CGRect(x: 1600, y: 200, width: 900, height: 600))
        ], main: 5)
    }

    func testFractionalCanvasScaleAndDesktopCoordinates() {
        var draft = pair
        draft.screens[1].frame.origin = CGPoint(x: -900, y: 200)
        let map = LayoutProjection(desktops: draft.desktops, size: CGSize(width: 540, height: 228))
        XCTAssertEqual(map.scale, 0.2, accuracy: 1e-8)
        XCTAssertEqual(map.canvas(draft.screens[1].frame), CGRect(x: 20, y: 54, width: 180, height: 120))
        XCTAssertEqual(map.target(draft.screens[1], delta: CGSize(width: 490, height: -160)),
                       CGPoint(x: 1550, y: -600))
    }

    func testGridUsesDesktopPointsAndRoundsNegativeOffsets() throws {
        var draft = pair
        let target = CGPoint(x: 1598, y: -161)
        let preview = try XCTUnwrap(draft.placement(9, to: target, tolerance: 20, grid: .regular))
        XCTAssertEqual(preview.frame.origin, CGPoint(x: 1600, y: -192))
        XCTAssertEqual(preview.vertical, 1600)
        XCTAssertNil(preview.horizontal)
        draft.move(9, to: target, tolerance: 20, grid: .regular)
        XCTAssertEqual(draft.screens[1].frame, preview.frame)
        XCTAssertTrue(draft.isValid)
        draft.move(9, to: target, tolerance: 20)
        XCTAssertEqual(draft.screens[1].frame.minY, -161)
    }

    func testEdgesAndCenterWinOverGridForDifferentSizes() throws {
        for (x, expected, guide) in [(7, 0, 0), (363, 350, 800), (690, 700, 1600)] {
            let point = CGPoint(x: x, y: -608)
            let preview = try XCTUnwrap(pair.placement(9, to: point, tolerance: 16, grid: .coarse))
            XCTAssertEqual(preview.frame.origin, CGPoint(x: expected, y: -600))
            XCTAssertEqual(preview.vertical, CGFloat(guide))
            XCTAssertEqual(preview.horizontal, 0)
        }
        var draft = pair
        draft.screens[1].frame.size.height = 599
        let odd = try XCTUnwrap(draft.placement(9, to: CGPoint(x: -895, y: 195), tolerance: 12, grid: .fine))
        XCTAssertEqual(odd.frame.origin, CGPoint(x: -900, y: 201))
        XCTAssertEqual(odd.horizontal, 500)
        XCTAssertEqual(odd.vertical, 0)
    }

    func testBypassStillAttachesWithoutOverlapAndPreservesMainOrigin() {
        var draft = pair
        draft.move(9, to: CGPoint(x: 1579, y: 198), tolerance: 0, grid: .off)
        XCTAssertEqual(draft.screens[1].frame.origin, CGPoint(x: 1600, y: 198))
        draft.move(5, to: CGPoint(x: 1580, y: 797), tolerance: 12, grid: .regular)
        XCTAssertEqual(draft.screens[0].frame.origin, .zero)
        XCTAssertTrue(draft.screens[0].frame.intersection(draft.screens[1].frame).isEmpty)
        XCTAssertTrue(draft.isValid)
    }

    func testMirrorIsNeitherAnchorNorDragTarget() {
        var draft = pair
        draft.screens.append(LayoutScreen(id: 12, uuid: "C", name: "副屏",
                                          frame: CGRect(x: 0, y: -600, width: 900, height: 600), mirror: 5))
        XCTAssertNil(draft.placement(12, to: .zero, tolerance: 20, grid: .coarse))
        let preview = draft.placement(9, to: CGPoint(x: 1, y: -600), tolerance: 20, grid: .coarse)
        XCTAssertEqual(preview?.frame, draft.screens[2].frame)
        XCTAssertEqual(preview?.peer, draft.screens[0].frame)
    }

    @MainActor func testIdentifyUsesLiveMirrorSourceAndRejectsReusedIDs() {
        var live = pair
        let draft = pair
        live.mirror(9, from: 5)
        var badges: [LayoutBadge] = []
        var closes = 0
        let labels = LayoutIdentification(read: { live }, present: { badge in
            badges.append(badge)
            return { closes += 1 }
        })
        XCTAssertTrue(badges.isEmpty)
        labels.show(draft, only: 9)
        XCTAssertEqual(badges, [LayoutBadge(id: 5, number: 1, name: "主屏", mirrors: [2])])
        live.screens[1] = LayoutScreen(id: 9, uuid: "C", name: "笔记本", frame: pair.screens[1].frame)
        labels.show(draft)
        XCTAssertNotNil(labels.warning)
        XCTAssertEqual(closes, 1)
        XCTAssertEqual(badges.count, 1)
        labels.hide()
        XCTAssertNil(labels.warning)
        XCTAssertEqual(closes, 1)
    }

    @MainActor func testRepeatedIdentificationReplacesOnlyItsOwnWindowsAndTimesOut() async throws {
        let draft = pair
        var closed: [Int] = []
        let labels = LayoutIdentification(read: { draft }, present: { badge in
            { closed.append(badge.number) }
        })
        labels.show(draft)
        labels.show(draft, only: 9, duration: .zero)
        XCTAssertEqual(closed, [1, 2])
        for _ in 0..<100 where closed.count == 2 { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(closed, [1, 2, 2])
        labels.hide()
        XCTAssertEqual(closed, [1, 2, 2])
    }
}
