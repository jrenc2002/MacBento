/**
 * [INPUT]: 合成 sRGB 色值、独立的最近记录和临时偏好域。
 * [OUTPUT]: 验证开发者文本、命名色读写、删除复核与历史隔离。异常偏好必须原样保留。
 * [POS]: Pixel 的离线回归。不读取屏幕、剪贴板或个人偏好。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class ColorSwatchTests: XCTestCase {
    func testCodeUsesOpaqueSRGBWithExplicitColorSpace() throws {
        let color = try XCTUnwrap(PixelColor("#007AFF"))
        XCTAssertEqual(color.code(.css), "color: #007AFF;")
        XCTAssertEqual(color.code(.swiftUI), "Color(.sRGB, red: 0, green: 0.478431, blue: 1)")
        XCTAssertEqual(color.code(.appKit), "NSColor(srgbRed: 0, green: 0.478431, blue: 1, alpha: 1)")
    }

    func testEveryUnitChannelRoundTripsWithoutLocaleSeparators() throws {
        for value in UInt8.min...UInt8.max {
            let color = PixelColor(red: value, green: 255 - value, blue: value / 2)
            let parts = color.code(.unitRGB).components(separatedBy: ", ").compactMap { Double($0) }
            guard parts.count == 3 else { return XCTFail(color.code(.unitRGB)) }
            XCTAssertEqual(PixelColor(sRGBRed: parts[0], green: parts[1], blue: parts[2]), color)
        }
    }

    private func withStore(_ check: (ColorSwatchStore, UserDefaults) throws -> Void) throws {
        let suite = "MacBentoTests.ColorSwatch.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try check(ColorSwatchStore(defaults: defaults), defaults)
    }

    @MainActor func testReadSelectAndClearLeaveFavoritesUntouched() async throws {
        try withStore { store, defaults in
            let palette = PixelPalette()
            let blue = try XCTUnwrap(PixelColor("007AFF"))
            palette.select(blue)
            XCTAssertTrue(try store.read().isEmpty)
            XCTAssertNil(defaults.object(forKey: ColorSwatchStore.key))
            let entry = try ColorSwatch(name: "  链接色  ", color: blue)
            XCTAssertEqual(entry.name, "链接色")
            XCTAssertEqual(try store.save(entry), [entry])
            palette.clear()
            let reopened = try ColorSwatchStore(defaults: defaults).read()
            XCTAssertEqual(reopened, [entry])
            XCTAssertTrue(palette.colors.isEmpty)
            palette.select(try XCTUnwrap(reopened.first).color)
            XCTAssertTrue(try store.remove(entry).isEmpty)
            XCTAssertNil(defaults.object(forKey: ColorSwatchStore.key))
            XCTAssertEqual(palette.colors, [blue])
        }
    }

    func testRejectsDuplicateAndInvalidNamesAndStaleDeletion() throws {
        try withStore { store, _ in
            let first = try ColorSwatch(name: "Primary", color: XCTUnwrap(PixelColor("00F")))
            let second = try ColorSwatch(name: "primary", color: XCTUnwrap(PixelColor("0FF")))
            for name in ["  ", "错\n行", "错\t行", String(repeating: "色", count: 41)] {
                XCTAssertThrowsError(try ColorSwatch(name: name, color: first.color))
            }
            _ = try store.save(first)
            XCTAssertThrowsError(try store.save(second))
            XCTAssertEqual(try store.read(), [first])
            _ = try store.remove(first)
            _ = try store.save(second)
            XCTAssertThrowsError(try store.remove(first))
            XCTAssertEqual(try store.read(), [second])
        }
    }

    func testFullListPreservesAllEntriesInOrder() throws {
        try withStore { store, _ in
            let blue = try XCTUnwrap(PixelColor("00F"))
            let entries = try (1...ColorSwatchStore.capacity).map { try ColorSwatch(name: "色 \($0)", color: blue) }
            for entry in entries { _ = try store.save(entry) }
            XCTAssertThrowsError(try store.save(ColorSwatch(name: "额外", color: blue)))
            XCTAssertEqual(try store.read(), entries)
        }
    }

    func testCorruptOrUnknownStorageCannotBeOverwritten() throws {
        try withStore { store, defaults in
            let blue = try ColorSwatch(name: "蓝", color: XCTUnwrap(PixelColor("00F")))
            let value = ["name": blue.name, "hex": blue.color.hex]
            let fixtures: [Any] = ["unknown", [value, value], [["hex": "#0055GG", "name": "坏色"]],
                                   [["hex": "#FFFFFF", "name": "未来", "extra": "value"]]]
            for fixture in fixtures {
                defaults.set(fixture, forKey: ColorSwatchStore.key)
                XCTAssertThrowsError(try store.read())
                XCTAssertThrowsError(try store.save(blue))
                XCTAssertThrowsError(try store.remove(blue))
                let raw = try XCTUnwrap(defaults.object(forKey: ColorSwatchStore.key) as? NSObject)
                XCTAssertTrue(raw.isEqual(fixture))
            }
        }
    }
}
