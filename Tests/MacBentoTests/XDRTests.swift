/**
 * [INPUT]: 合成标准、偏色、截断和损坏的色表。内存读写替代 CoreGraphics，余量和时间由用例直接提供。
 * [OUTPUT]: 验证硬件与电源门槛、预热、倍数、期限、整条曲线、复核、归还和冲突停止。
 * [POS]: Color 的离线实验路径。不得打开窗口、读取屏幕、写入设备或切换真实配置。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import IOKit.ps
import XCTest
@testable import MacBento

final class XDRTests: XCTestCase {
    private static let ramp = (0...32).map { Float($0) / 32 }

    private static func gray(_ values: [Float]) -> ToneCurve {
        ToneCurve(red: values, green: values, blue: values)
    }

    private static var original: ToneCurve { gray(ramp) }

    func testOnlyIdentifiedBuiltInXDRAndHealthyPowerPass() {
        func eligible(_ name: String = "Liquid Retina XDR", internalPanel: Bool = true, native: Bool = true,
                      vendor: UInt32 = 0x0610, peak: Double = 2) -> Bool {
            XDRConditions.supported(builtIn: internalPanel, appleSilicon: native, vendor: vendor, name: name,
                                    potential: peak)
        }
        XCTAssertTrue(eligible())
        XCTAssertFalse(eligible("Liquid Retina"))
        XCTAssertFalse(eligible("Pro Display XDR", internalPanel: false))
        XCTAssertFalse(eligible(native: false))
        XCTAssertFalse(eligible(vendor: 0))
        for value in [Double.nan, .infinity, -1, 0, 1, 1.01] { XCTAssertFalse(eligible(peak: value)) }
        let none = kIOPSLowBatteryWarningNone
        XCTAssertNoThrow(try XDRConditions.checkPower(lowPower: false, thermal: .fair, warning: none))
        XCTAssertThrowsError(try XDRConditions.checkPower(lowPower: true, thermal: .nominal, warning: none))
        for warning in [kIOPSLowBatteryWarningEarly, kIOPSLowBatteryWarningFinal] {
            XCTAssertThrowsError(try XDRConditions.checkPower(lowPower: false, thermal: .nominal, warning: warning))
        }
        for state in [ProcessInfo.ThermalState.serious, .critical] {
            XCTAssertThrowsError(try XDRConditions.checkPower(lowPower: false, thermal: state, warning: none))
        }
    }

    func testCurveDoesNotRelaxNormalToneValidationOrClipAtSDRWhite() throws {
        let baseline = ToneCurve(red: Self.ramp, green: Self.ramp.map { $0 * 0.995 }, blue: Self.ramp)
        let curve = try XDRCurve(original: baseline, gain: 1.5)
        XCTAssertTrue(baseline.isUsable)
        XCTAssertFalse(curve.expanded.isUsable)
        XCTAssertEqual(curve.expanded.red.first, 0)
        XCTAssertEqual(curve.expanded.red.last, 1.5)
        XCTAssertEqual(curve.expanded.green, baseline.green.map { $0 * 1.5 })
        XCTAssertEqual(curve.expanded.blue, baseline.blue.map { $0 * 1.5 })
        XCTAssertFalse(XDRCurve.matches(curve.original, curve.expanded))
        for value in [Double.nan, .infinity, -1, 0, 1, 1.04, 1.51] {
            XCTAssertThrowsError(try XDRCurve(original: baseline, gain: value))
        }
    }

    func testRejectsWrongShapeNonlinearAndBrokenBaselines() {
        var reversed = Self.ramp
        reversed.swapAt(9, 10)
        var nan = Self.ramp
        nan[10] = .nan
        for array in [[], [0, 1], reversed, nan, Self.ramp.map { $0 * $0 }, Self.ramp.map { $0 * 0.9 }] {
            XCTAssertThrowsError(try XDRCurve(original: Self.gray(array), gain: 1.1))
        }
        XCTAssertThrowsError(try XDRCurve(original: ToneCurve(red: [0], green: Self.ramp, blue: Self.ramp), gain: 1.25))
    }

    @MainActor private final class Framebuffer {
        var current: ToneCurve? = XDRTests.original
        var online = true
        var accept = true
        var writes = [ToneCurve]()
        var transform: (ToneCurve) -> ToneCurve = { $0 }

        func request() throws -> XDRChange {
            let curve = try XDRCurve(original: XDRTests.original, gain: 1.25)
            return XDRChange(curve: curve, samePanel: { self.online }, read: { self.current }, write: { value in
                self.writes.append(value)
                self.current = self.transform(value)
                return self.accept
            })
        }

        func begin() throws -> XDRChange {
            var trial = try request()
            try trial.sample(headroom: 1.25, elapsed: .zero)
            try trial.sample(headroom: 1.25, elapsed: .milliseconds(250))
            return trial
        }
    }

    @MainActor func testWarmupNeedsTwoSamplesAboveTheRequestedFactorAndDoesNotStackWrites() throws {
        let io = Framebuffer()
        var trial = try io.request()
        for value in [1.5, 1.2, 1.25] { try trial.sample(headroom: value, elapsed: .milliseconds(200)) }
        XCTAssertTrue(io.writes.isEmpty)
        try trial.sample(headroom: 1.25, elapsed: .seconds(1))
        try trial.sample(headroom: 2, elapsed: .seconds(12))
        XCTAssertEqual(io.writes, [trial.curve.expanded])
        XCTAssertThrowsError(try trial.sample(headroom: 2, elapsed: .seconds(15)))
        try trial.restore()
        try trial.restore()
        XCTAssertEqual(io.writes, [trial.curve.expanded, Self.original])
        XCTAssertFalse(trial.wrote)
    }

    @MainActor func testInvalidHeadroomWarmupTimeoutOrChangedBaselineNeverWrite() throws {
        let io = Framebuffer()
        for value in [Double.nan, .infinity, -1, 0, 0.9] {
            var trial = try io.request()
            XCTAssertThrowsError(try trial.sample(headroom: value, elapsed: .zero))
            try trial.restore()
        }
        var trial = try io.request()
        try trial.sample(headroom: 2, elapsed: .seconds(4))
        XCTAssertThrowsError(try trial.sample(headroom: 2, elapsed: .seconds(5)))
        io.current = Self.gray(Self.ramp.map { $0 * 0.85 })
        XCTAssertThrowsError(try io.begin())
        XCTAssertTrue(io.writes.isEmpty)
    }

    @MainActor func testClippingAndWriteFailuresAreVerifiedBeforeRollback() throws {
        for clip in [true, false] {
            let io = Framebuffer()
            if clip { io.transform = { Self.gray($0.red.map { min(1, $0) }) } }
            else { io.accept = false }
            var trial = try io.request()
            try trial.sample(headroom: 1.5, elapsed: .zero)
            XCTAssertThrowsError(try trial.sample(headroom: 1.5, elapsed: .seconds(1)))
            io.accept = true
            try trial.restore()
            XCTAssertEqual(io.writes, [trial.curve.expanded, Self.original])
            XCTAssertEqual(io.current, Self.original)
        }
    }

    @MainActor func testThirdPartyChangesReplacementAndUnknownCurveReceiveNoRollback() throws {
        for condition in 0...2 {
            let io = Framebuffer()
            var trial = try io.begin()
            switch condition {
            case 0: io.current = Self.gray(Self.ramp.map { $0 * 0.7 })
            case 1: io.online = false
            default: io.current = nil
            }
            XCTAssertThrowsError(try trial.sample(headroom: 1.5, elapsed: .seconds(2)))
            XCTAssertThrowsError(try trial.restore())
            XCTAssertEqual(io.writes, [trial.curve.expanded])
        }
    }

    @MainActor func testFallingHeadroomAndFailedRestorationNeverReportSuccess() throws {
        let io = Framebuffer()
        var trial = try io.begin()
        XCTAssertThrowsError(try trial.sample(headroom: 1.2, elapsed: .seconds(1)))
        let held = trial.curve.expanded
        io.transform = { _ in held }
        XCTAssertThrowsError(try trial.restore())
        XCTAssertTrue(trial.wrote)
        io.transform = { $0 }
        try trial.restore()
        XCTAssertFalse(trial.wrote)
        XCTAssertEqual(io.current, Self.original)
    }
}
