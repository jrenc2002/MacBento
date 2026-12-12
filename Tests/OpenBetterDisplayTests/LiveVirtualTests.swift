/**
 * [INPUT]: 仅在显式启用时调用 VirtualStore，驱动 AppKit 事件循环接收桌面变更。
 * [OUTPUT]: 验证临时虚拟屏的两个 HiDPI 档位、切换、还原和断开。
 * [POS]: 避开默认配置。只操作本次连接产生且不属于原桌面的显示器编号。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import XCTest
@testable import OpenBetterDisplay

final class LiveVirtualTests: XCTestCase {
    @MainActor private func waitFor(_ phase: String, _ condition: () -> Bool) async throws {
        // XCTest 没有运行应用的事件循环。分发系统事件后再检查新的模式快照。
        let deadline = Date(timeIntervalSinceNow: 5)
        while Date() < deadline {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(50))
            pumpEvents()
        }
        throw LiveFailure.timeout(phase)
    }

    @MainActor private func pumpEvents() {
        autoreleasepool {
            while let event = NSApp.nextEvent(matching: .any, until: .distantPast,
                                               inMode: .default, dequeue: true) {
                NSApp.sendEvent(event)
            }
        }
    }

    private enum LiveFailure: Error { case timeout(String) }

    @MainActor
    func testTemporaryHiDPIModes() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["OBD_TEST_VIRTUAL"] == "1",
                          "仅在允许短暂改变桌面数量时运行。")
        _ = NSApplication.shared
        let initial = DisplayCatalog.screens()
        let suite = "io.github.jrenc2002.OpenBetterDisplay.tests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = VirtualStore(defaults: defaults)
        var profile = store.draft()
        profile.width = 1280
        profile.height = 720
        profile.includeScaledModes = false
        profile.customModes = [VirtualMode(width: 1024, height: 576, refreshRate: 60)]
        store.save(profile)
        autoreleasepool { store.connect(profile) }
        defer { store.disconnect(profile.id) }
        XCTAssertNil(store.failures[profile.id])
        let id = try XCTUnwrap(store.connections[profile.id]?.displayID)
        func live() -> DisplayInfo? { DisplayCatalog.screens().first { $0.id == id } }
        try await waitFor("连接") { live() != nil }
        let desktop = try XCTUnwrap(live())
        guard !initial.contains(where: { $0.id == id || $0.uuid == desktop.uuid }),
              CGDisplayVendorNumber(id) == 0x3C44, CGDisplayIsInMirrorSet(id) == 0 else {
            return XCTFail("无法验证独立虚拟屏身份，跳过写入。")
        }
        let hidpi = desktop.modes.filter(\.hiDPI)
        print("HiDPI", hidpi.map(\.id))
        for mode in profile.modes {
            XCTAssertTrue(hidpi.contains {
                $0.width == mode.width && $0.height == mode.height && $0.pixelWidth == mode.width * 2
                    && $0.pixelHeight == mode.height * 2
            })
        }
        let next = try XCTUnwrap(hidpi.first {
            $0.width != desktop.current.width && [1024, 1280].contains($0.width)
        })
        let trial = ModeTrial()
        trial.preview(next, on: desktop)
        defer { trial.revert() }
        XCTAssertTrue(trial.pending)
        try await waitFor("切换") { live()?.current == next }
        trial.revert()
        try await waitFor("还原") { live()?.current == desktop.current }
        print("Restored", desktop.current.id, "after", next.id)
        autoreleasepool { store.disconnect(profile.id) }
        try await waitFor("断开") { !DisplayCatalog.isOnline(id) && live() == nil }
        let state = try await DisplayProperty.connected.read(desktop)
        XCTAssertEqual(state, "off")
        for previous in initial {
            XCTAssertEqual(DisplayCatalog.screens().first { $0.uuid == previous.uuid }?.current, previous.current)
        }
    }
}
