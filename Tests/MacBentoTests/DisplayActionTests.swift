/**
 * [INPUT]: 合成背光读数、设备身份与显示模式，模拟屏幕重连和刷新率变化。
 * [OUTPUT]: 验证自动化入口按完整模式选档。背光写入后返回核验值，拒绝无效请求和设备替换。
 * [POS]: 快捷指令与命令行的共用执行层测试。不修改系统设置或启动快捷指令。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class DisplayActionTests: XCTestCase {
    func testExactModeIncludesPixelsAndVariableRate() throws {
        let current = DisplayMode(width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, milliHz: 60000)
        let variable = DisplayMode(width: 1280, height: 720, pixelWidth: 2560, pixelHeight: 1440, milliHz: 0)
        let different = DisplayMode(width: 1280, height: 720, pixelWidth: 3840, pixelHeight: 2160, milliHz: 0)
        let command = ModeCommand(exact: variable)
        XCTAssertThrowsError(try command.select(current: current, available: [current, different]))
        XCTAssertEqual(try command.select(current: current, available: [different, variable]), variable)
        XCTAssertEqual(try command.select(current: variable, available: []), variable)
    }

    @MainActor func testBacklightReturnsActualLevelAndChecksIdentity() async throws {
        var measured = 0.25
        let sample = try await BacklightSample.setVerified(0.52, isCurrent: { true },
            read: { BacklightSample(level: measured, tolerance: 0.025) },
            write: { value in
                XCTAssertEqual(value, 0.52)
                measured = 0.50
            })
        XCTAssertEqual(sample.level, 0.50)
        for value in [Double.nan, -0.5, 1.01, 0.5] {
            var matches = true
            do {
                _ = try await BacklightSample.setVerified(value, isCurrent: { matches }, read: {
                    XCTAssertEqual(value, 0.5)
                    matches = false
                    return BacklightSample(level: 0.2)
                }, write: { _ in XCTFail("未核实目标却尝试写入") })
                XCTFail("应拒绝无效输入或已替换的设备")
            } catch let error as HardwareError {
                XCTAssertEqual(error, value == 0.5 ? .noDevice : .range)
            }
        }
    }
}
