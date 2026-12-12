/**
 * [INPUT]: 合成的十六进制和 RGB 文本、sRGB 浮点分量与独立的会话记录。
 * [OUTPUT]: 验证文本往返、异常拒绝、量化、色相分区、灰阶和最近颜色去重。
 * [POS]: Pixel 的离线测试。不调取屏幕或剪贴板。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class PixelTests: XCTestCase {
    func testHexAndRGBRoundTrips() throws {
        let expected = PixelColor(red: 0, green: 170, blue: 255)
        for text in ["#0Af", "0aF", "00AAFF", " #00aaff\n", "0 170 255", "0,170,255",
                     "RGB(0, 170, 255)", "rgb(0 170 255)"] {
            XCTAssertEqual(PixelColor(text), expected, text)
        }
        XCTAssertEqual(expected.hex, "#00AAFF")
        XCTAssertEqual(expected.rgb, "rgb(0, 170, 255)")
        for index in UInt8.min...UInt8.max {
            let color = PixelColor(red: index, green: 255 - index, blue: index / 2)
            XCTAssertEqual(PixelColor(color.hex), color)
            XCTAssertEqual(PixelColor(color.rgb), color)
        }
    }

    func testMalformedColorsDoNotProduceSamples() {
        for text in ["", "#", "#aa", "#AABB", "##FFF", "abcdex", "00AAFF00", "#+F0", "+abcd0", "#1 2 3",
                     "rgb(0, 256, 1)", "rgb(-1, 0, 0)", "rgb(0,,2)", "rgb(100%,0%,0%)", "rgb(1 2,3)",
                     "0, 1, 2,", "rgb(1,2,3", "0.5 0 0", "rgb(1,2)", "rgba(12, 21, 33, 1)"] {
            XCTAssertNil(PixelColor(text), text)
        }
    }

    func testSamplerQuantizesAndRejectsNonFiniteChannels() {
        XCTAssertEqual(PixelColor(sRGBRed: -0.1, green: 0.5, blue: 1.2)?.hex, "#0080FF")
        XCTAssertNil(PixelColor(sRGBRed: .nan, green: 0, blue: 1))
        XCTAssertNil(PixelColor(sRGBRed: 0, green: -.infinity, blue: 1))
        XCTAssertNil(PixelColor(sRGBRed: 0, green: 1, blue: .infinity))
    }

    func testHSLForPrimariesWraparoundGraysAndMixedColors() {
        for (index, hex) in ["F00", "FF0", "0F0", "0FF", "00F", "F0F"].enumerated() {
            XCTAssertEqual(PixelColor(hex)?.hsl, "hsl(\(index * 60), 100%, 50%)")
        }
        XCTAssertEqual(PixelColor("#000")?.hsl, "hsl(0, 0%, 0%)")
        XCTAssertEqual(PixelColor("#FFF")?.hsl, "hsl(0, 0%, 100%)")
        XCTAssertEqual(PixelColor("#808080")?.hsl, "hsl(0, 0%, 50.2%)")
        XCTAssertEqual(PixelColor("#336699")?.hsl, "hsl(210, 50%, 40%)")
        XCTAssertEqual(PixelColor("#CC99BB")?.hsl, "hsl(320, 33.33%, 70%)")
        XCTAssertEqual(PixelColor("#007AFF")?.hsl, "hsl(211.29, 100%, 50%)")
    }

    @MainActor func testRecentColorsDeduplicateMoveToFrontExpireAndClear() async throws {
        let palette = PixelPalette()
        XCTAssertTrue(palette.colors.isEmpty)
        for red in UInt8(0)...12 {
            palette.select(PixelColor(red: red, green: 0, blue: 0))
        }
        XCTAssertEqual(palette.colors.count, 12)
        XCTAssertEqual(palette.colors.last?.red, 1)
        palette.select(try XCTUnwrap(PixelColor("#030000")))
        palette.select(try XCTUnwrap(PixelColor("3, 0, 0")))
        XCTAssertEqual(palette.colors.map(\.red), [3, 12, 11, 10, 9, 8, 7, 6, 5, 4, 2, 1])
        palette.clear()
        XCTAssertTrue(palette.colors.isEmpty)
    }
}
