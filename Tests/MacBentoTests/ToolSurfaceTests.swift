/**
 * [INPUT]: ToolsPanel 和 CapturePanel 使用真实布局。ScreenCaptureKit 只读取本进程的指定窗口。
 * [OUTPUT]: 核对系统合成后首页、截屏与录屏三个按钮组的文字。可通过 MACBENTO_TEST_FOREGROUND 指定截图目录。
 * [POS]: 验证玻璃所在的合成层。不枚举其他进程的窗口，不读取桌面、指针或触发录屏操作。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import ScreenCaptureKit
import SwiftUI
import XCTest
@testable import MacBento

#if compiler(>=6.2)
final class ToolSurfaceTests: XCTestCase {
    @MainActor func testGroupedToolLabelsRemainLegible() async throws {
        guard #available(macOS 26, *) else { throw XCTSkip("系统玻璃自 macOS 26 起启用") }
        _ = NSApplication.shared
        guard let screen = NSScreen.screens.min(by: { $0.frame.minX < $1.frame.minX }) else {
            throw XCTSkip("需要可用的窗口合成器")
        }
        // --- 系统仅合成与屏幕相交的窗口。在最左屏的左下角保留一点交集。 ---
        let rect = NSRect(x: screen.frame.minX - 713, y: screen.frame.minY - 899, width: 714, height: 900)
        let home = try await snapshot(ToolsPanel(catalog: ToolGroup.utilities), rect, "Home")
        let capture = try await snapshot(CapturePanel(), rect, "Capture")
        // 固定窗口内只测标题区。为整屏目标的多屏提示留出一行高度，不计相邻开关和图标。
        checkTitle(home, CGRect(x: 80, y: 118, width: 100, height: 23), "快速分屏")
        checkTitle(capture, CGRect(x: 300, y: 151, width: 114, height: 53), "截取选区")
        checkTitle(capture, CGRect(x: 472, y: 540, width: 114, height: 54), "录制选区")
    }

    @available(macOS 26, *)
    @MainActor private func snapshot(_ root: some View, _ rect: NSRect, _ name: String) async throws -> NSBitmapImageRep {
        let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.appearance = NSAppearance(named: .aqua)
        window.hasShadow = false
        window.ignoresMouseEvents = true
        let view = NSHostingView(rootView: root.frame(width: rect.width, height: rect.height))
        window.contentView = view
        window.setFrameOrigin(rect.origin)
        window.orderBack(nil)
        view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(500))
        let content = try await SCShareableContent.currentProcess
        let source = try XCTUnwrap(content.windows.first { $0.windowID == CGWindowID(window.windowNumber) })
        let config = SCStreamConfiguration()
        config.width = Int(rect.width) * 2
        config.height = Int(rect.height) * 2
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        let filter = SCContentFilter(desktopIndependentWindow: source)
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        let bitmap = NSBitmapImageRep(cgImage: image)
        if let folder = ProcessInfo.processInfo.environment["MACBENTO_TEST_FOREGROUND"] {
            let file = URL(fileURLWithPath: folder).appendingPathComponent(name + ".png")
            try bitmap.representation(using: .png, properties: [:])?.write(to: file)
        }
        return bitmap
    }

    private func checkTitle(_ bitmap: NSBitmapImageRep, _ area: CGRect, _ title: String) {
        // 浅色窗口中，四个汉字的笔画应明显暗于背景。忽略描边和抗锯齿边缘。
        var darkPixels = 0
        for y in Int(area.minY * 2)..<Int(area.maxY * 2) {
            for x in Int(area.minX * 2)..<Int(area.maxX * 2) {
                if let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                   max(color.redComponent, color.greenComponent, color.blueComponent) < 0.5 {
                    darkPixels += 1
                }
            }
        }
        XCTAssertGreaterThan(darkPixels, 100, "\(title) 标题被玻璃遮挡")
    }
}
#endif
