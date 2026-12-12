/**
 * [INPUT]: 使用独立偏好、临时文件、合成夜览状态和系统内置色彩配置。
 * [OUTPUT]: 验证明暗曲线逐位兼容、通道隔离、暂停调色、收藏、夜览时段与还原，用 ColorSync 检查 ICC 像素。
 * [POS]: Color 离线测试。设备与系统偏好均不写入。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import ColorSync
import Foundation
import XCTest
@testable import MacBento

final class ColorTests: XCTestCase {
    private final class MemoryDefaults: UserDefaults {
        private var entries = [String: String]()
        override func string(forKey key: String) -> String? { entries[key] }
        override func set(_ value: Any?, forKey key: String) { entries[key] = value as? String }
        override func removeObject(forKey key: String) { entries[key] = nil }
    }

    func testFavoritesValidateSlotFileAndDisplayIdentity() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = directory.appendingPathComponent("first.icc")
        let second = directory.appendingPathComponent("second.icc")
        let alias = directory.appendingPathComponent("alias.icc")
        try Data().write(to: first)
        try Data().write(to: second)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: first)
        let installed = [DisplayProfile(id: first, name: "A"), DisplayProfile(id: second, name: "B")]
        let storage = MemoryDefaults()
        let shelf = ProfileFavorites(displayUUID: "device-a", defaults: storage)
        let reloaded = ProfileFavorites(displayUUID: "DEVICE-A", defaults: storage)
        XCTAssertThrowsError(try shelf.save(first, in: 0, installed: installed))
        XCTAssertThrowsError(try shelf.save(first, in: 6, installed: installed))
        XCTAssertThrowsError(try shelf.save(first, in: 2, installed: []))
        XCTAssertThrowsError(try shelf.clear(6))
        try shelf.save(alias, in: 1, installed: installed)
        try shelf.save(second, in: 5, installed: installed)
        XCTAssertTrue(ProfileFavorites(displayUUID: "device-b", defaults: storage).urls().isEmpty)
        XCTAssertEqual(reloaded.urls().count, 2)
        let rows = reloaded.rows(installed: installed, current: alias)
        XCTAssertEqual(rows.count, 5)
        XCTAssertTrue(rows[0].isCurrent)
        XCTAssertFalse(rows[4].isCurrent)
        XCTAssertEqual(reloaded.available(in: 1, installed: installed)?.name, "A")
        XCTAssertNil(reloaded.available(in: 1, installed: [installed[1]]))
        try FileManager.default.removeItem(at: first)
        XCTAssertNil(reloaded.available(in: 1, installed: installed))
        XCTAssertNotNil(reloaded.rows(installed: installed, current: nil)[0].saved)
        try reloaded.save(second, in: 1, installed: installed)
        XCTAssertEqual(shelf.available(in: 1, installed: installed)?.name, "B")
        try shelf.clear(1)
        XCTAssertNil(reloaded.urls()[1])
        XCTAssertNotNil(reloaded.urls()[5])
    }

    func testSuspendedImageRetainsParametersAndUsesLatestGroupChange() {
        var adjustment = ToneAdjustment(settings: ToneSettings(temperature: 0.5))
        XCTAssertNotEqual(adjustment.effective, ToneSettings())
        adjustment.suspended = true
        adjustment.settings.gamma = 1.35
        XCTAssertEqual(adjustment.effective, ToneSettings())
        adjustment.suspended = false
        XCTAssertEqual(adjustment.effective, ToneSettings(temperature: 0.5, gamma: 1.35))
    }

    func testNightShiftDecodesOvernightInterval() throws {
        let words: [UInt64] = [(2 << 32) | 0x010100, (10 << 32) | 22, (25 << 32) | 7, 0, 1]
        let status = try XCTUnwrap(NightShiftStatus(words: words))
        XCTAssertTrue(status.enabled)
        XCTAssertTrue(status.permitsSunset)
        XCTAssertEqual(status.mode, .custom)
        XCTAssertEqual(status.interval?.fields, [22, 10, 7, 25])
    }

    func testNightShiftRejectsMissingOrDisabledStatusAndInvalidClock() {
        XCTAssertNil(NightShiftStatus(words: []))
        XCTAssertNil(NightShiftStatus(words: [0, 0, 0, 0, 0]))
        XCTAssertNil(NightShiftStatus(words: [0, 0, 0, 1, 1]))
        let status = NightShiftStatus(words: [8 << 32, 24, 0, 0, 1])
        XCTAssertNil(status?.interval)
        XCTAssertNil(status?.mode)
        XCTAssertNil(NightShiftStatus.Interval(start: 0, end: 0).fields)
        XCTAssertNil(NightShiftStatus.Interval(start: 1, end: 1440).fields)
    }

    func testSystemColorNeedsReadbackBeforeReportingChange() {
        var snapshot = SystemColor.Snapshot()
        XCTAssertFalse(snapshot.confirms(.trueTone(false)))
        XCTAssertFalse(snapshot.confirms(.night(false)))
        snapshot.trueTone = false
        snapshot.warmth = 0.503
        XCTAssertTrue(snapshot.confirms(.trueTone(false)))
        XCTAssertTrue(snapshot.confirms(.warmth(0.5)))
        XCTAssertFalse(snapshot.confirms(.warmth(0.8)))
    }

    private let original = ToneCurve(red: [0, 0.2, 1], green: [0, 0.4, 1], blue: [0, 0.6, 1])
    private let swap = """
    LUT_3D_SIZE 2
    0 0 0
    0 0 1
    0 1 0
    0 1 1
    1 0 0
    1 0 1
    1 1 0
    1 1 1
    """

    private func convert(_ style: RetouchProfile, colorSpace: CFString) throws -> [Float] {
        let base = try XCTUnwrap(ColorSyncProfileCreateWithName(colorSpace)?.takeRetainedValue())
        let data = try XCTUnwrap(ColorSyncProfileCopyData(base, nil)?.takeRetainedValue() as Data?)
        let generated = try style.generate(from: data, name: "MacBento-Test")
        let profile = try XCTUnwrap(ColorSyncProfileCreate(generated as CFData, nil)?.takeRetainedValue())
        XCTAssertTrue(ColorSyncProfileVerify(profile, nil, nil))
        XCTAssertEqual(ColorSyncProfileCopyDescriptionString(profile)?.takeRetainedValue() as String?,
                       "MacBento-Test")
        return try RetouchProfile.convert([1, 0, 0, 0.5, 0.25, 0.75], from: base, to: profile)
    }

    func testColorSyncConvertsRedBlueAndMidtonesForICC2And4() throws {
        let cube = try StreamCube(name: "swap.cube", text: swap)
        for name in [kColorSyncSRGBProfile.takeUnretainedValue(), kColorSyncDisplayP3Profile.takeUnretainedValue()] {
            let result = try convert(RetouchProfile(cube: cube), colorSpace: name)
            let expected: [Float] = [0, 0, 1, 0.75, 0.25, 0.5]
            for (value, target) in zip(result, expected) { XCTAssertEqual(value, target, accuracy: 0.005) }
            let half = try convert(RetouchProfile(cube: cube, strength: 0.5), colorSpace: name)
            XCTAssertEqual(half[0], 0.5, accuracy: 0.005)
            XCTAssertEqual(half[2], 0.5, accuracy: 0.005)
        }
    }

    func testColorSyncConvertsSaturationAndHue() throws {
        let name = kColorSyncSRGBProfile.takeUnretainedValue()
        let gray = try convert(RetouchProfile(saturation: 0), colorSpace: name)
        XCTAssertEqual(gray[0], gray[1], accuracy: 0.005)
        XCTAssertEqual(gray[1], gray[2], accuracy: 0.005)
        let rotated = try convert(RetouchProfile(hue: 120), colorSpace: name)
        XCTAssertEqual(rotated[0], 0, accuracy: 0.005)
        XCTAssertEqual(rotated[1], 1, accuracy: 0.005)
        XCTAssertEqual(rotated[2], 0, accuracy: 0.005)
    }

    func testRefusesBlackDisplayProfile() throws {
        let cube = try StreamCube(name: "black.cube", text: swap.replacingOccurrences(of: "1", with: "0"))
        XCTAssertThrowsError(try convert(RetouchProfile(cube: cube), colorSpace: kColorSyncSRGBProfile.takeUnretainedValue())) {
            guard case RetouchProfile.Issue.flat = $0 else { return XCTFail("色表错误类型不符") }
        }
    }

    func testDimmingRetainsVisibleDesktop() {
        XCTAssertEqual(ColorController.shadeOpacity(-1), 0.9)
        XCTAssertEqual(ColorController.shadeOpacity(0), 0.9)
        XCTAssertEqual(ColorController.shadeOpacity(0.5), 0.45)
        XCTAssertEqual(ColorController.shadeOpacity(1), 0)
        XCTAssertEqual(ColorController.shadeOpacity(2), 0)
        XCTAssertEqual(ColorController.shadeOpacity(.nan), 0)
    }

    func testNeutralCurvePreservesCalibration() {
        XCTAssertEqual(original.applying(ToneSettings()), original)
        let warm = original.applying(ToneSettings(temperature: 1))
        let cool = original.applying(ToneSettings(temperature: -1))
        XCTAssertEqual(warm.red, original.red)
        XCTAssertLessThan(warm.blue[1], original.blue[1])
        XCTAssertLessThan(cool.red[1], original.red[1])
        XCTAssertEqual(cool.blue, original.blue)
    }

    func testCurveAdjustsMidtonesAndClampsHighlights() {
        let adjusted = original.applying(ToneSettings(contrast: 1.6, gamma: 2, green: 1.5))
        XCTAssertTrue(adjusted.isUsable)
        XCTAssertEqual(adjusted.blue.first, 0)
        XCTAssertEqual(adjusted.green.last, 1)
        XCTAssertGreaterThan(adjusted.green[1], original.green[1])
    }

    func testNeutralChannelControlsPreserveLegacyCurveBits() {
        let samples = (0...256).map { Float($0) / 256 }
        let source = ToneCurve(red: samples, green: samples, blue: samples)
        let settings = ToneSettings(temperature: -0.3, contrast: 1.15, gamma: 1.25, red: 1.2, green: 0.9, blue: 1.1)
        let adjusted = source.applying(settings)
        func legacy(_ gain: Double) -> [UInt32] {
            samples.map { sample in
                let tone = pow(Double(sample), 1 / settings.gamma)
                let value = ((tone - 0.5) * settings.contrast + 0.5) * gain
                return Float(min(1, max(0, value))).bitPattern
            }
        }
        XCTAssertEqual(source.applying(ToneSettings()).red.map(\.bitPattern), samples.map(\.bitPattern))
        XCTAssertEqual(adjusted.red.map(\.bitPattern), legacy(settings.gains.red))
        XCTAssertEqual(adjusted.green.map(\.bitPattern), legacy(settings.gains.green))
        XCTAssertEqual(adjusted.blue.map(\.bitPattern), legacy(settings.gains.blue))
    }

    func testGammaMultipliesPerChannelAndSuspendsTogether() {
        var settings = ToneSettings(gamma: 2)
        settings.redCurve.gamma = 0.5
        settings.blueCurve.gamma = 2
        var adjustment = ToneAdjustment(settings: settings, suspended: true)
        XCTAssertEqual(original.applying(adjustment.effective), original)
        adjustment.suspended = false
        let result = original.applying(adjustment.effective)
        XCTAssertEqual(result.red, original.red)
        XCTAssertEqual(result.green[1], sqrt(original.green[1]), accuracy: 0.00001)
        XCTAssertEqual(result.blue[1], sqrt(sqrt(original.blue[1])), accuracy: 0.00001)
        XCTAssertEqual(original.applying(ToneAdjustment().effective), original)
    }

    func testHighlightsAndShadowsAffectOnlySelectedRangesAndChannels() {
        let samples: [Float] = [0, 0.25, 0.5, 0.75, 1]
        let source = ToneCurve(red: samples, green: samples, blue: samples)
        var settings = ToneSettings()
        settings.redCurve.shadows = 1
        settings.greenCurve.highlights = -1
        let result = source.applying(settings)
        XCTAssertEqual(result.red, [0, 0.3125, 0.5, 0.75, 1])
        XCTAssertEqual(result.green, [0, 0.25, 0.5, 0.6875, 1])
        XCTAssertEqual(result.blue, samples)
        settings.shadows = -1
        settings.highlights = 1
        let combined = source.applying(settings)
        XCTAssertEqual(combined.red[1], samples[1])
        XCTAssertEqual(combined.green[3], samples[3])
        XCTAssertEqual(combined.blue, [0, 0.1875, 0.5, 0.8125, 1])
    }

    func testExtremeCurvesStayMonotonicAndBounded() {
        let samples = (0...1024).map { Float($0) / 1024 }
        let source = ToneCurve(red: samples, green: samples, blue: samples)
        for gamma in [0.5, 2.0] {
            for highlights in [-1.0, 1.0] {
                for shadows in [-1.0, 1.0] {
                    var settings = ToneSettings(gamma: gamma, highlights: highlights, shadows: shadows)
                    settings.greenCurve = .init(gamma: gamma, highlights: highlights, shadows: shadows)
                    let result = source.applying(settings)
                    XCTAssertTrue(result.isUsable)
                    XCTAssertEqual(result.green.first, 0)
                    XCTAssertEqual(result.green.last, 1)
                    XCTAssertEqual(result.green, result.green.sorted())
                }
            }
        }
    }

    func testRejectsBlackAndMalformedCurves() {
        XCTAssertFalse(ToneCurve(red: [0, 0], green: [0, 0], blue: [0, 0]).isUsable)
        XCTAssertFalse(ToneCurve(red: [0, 1], green: [0], blue: [0, 1]).isUsable)
        XCTAssertFalse(ToneCurve(red: [0, 1], green: [.nan, 1], blue: [0, 1]).isUsable)
    }

    func testFactoryProfileAndOverridesRemainDistinct() {
        let file = URL(fileURLWithPath: "/Profiles/Example.icc")
        let factory: [String: Any] = ["default": "42", "42": [:], "43": [:]]
        func resolve(_ custom: [String: Any]) -> ProfileSelection? {
            ProfileSelection.selection(factory: factory, custom: custom, defaultKey: "default")
        }
        XCTAssertEqual(resolve(["42": file]), .custom(file))
        XCTAssertEqual(resolve(["43": file]), .factory)
        XCTAssertEqual(resolve(["42": NSNull()]), .factory)
        XCTAssertNil(resolve(["42": 42]))
        XCTAssertNil(ProfileSelection.selection(factory: ["1": [:], "2": [:]], custom: [:], defaultKey: "default"))
    }

    func testRollbackRecognizesColorSyncCanonicalURL() {
        let candidate = ProfileSelection.custom(URL(fileURLWithPath: "/tmp"))
        let resolved = ProfileSelection.custom(URL(fileURLWithPath: "/private/tmp"))
        XCTAssertTrue(candidate.matches(resolved))
        XCTAssertFalse(candidate.matches(.factory))
        XCTAssertFalse(candidate.matches(.custom(URL(fileURLWithPath: "/Library"))))
    }
}
