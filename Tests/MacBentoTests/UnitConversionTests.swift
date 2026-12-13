/**
 * [INPUT]: 中文、英文、全角与包含单位符号的搜索词。所有输入通过 QuickCalculation 进入。
 * [OUTPUT]: 验证换算精度、温标边界、前缀大小写、像素等分和不应拦截的普通搜索。
 * [POS]: 单位换算的离线回归。只比较结果文本，不读写剪贴板或系统设置。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class UnitConversionTests: XCTestCase {
    func testLengthAndInchSeparator() {
        XCTAssertEqual(QuickCalculation.evaluate("27 英寸转厘米"), "68.58 cm")
        XCTAssertEqual(QuickCalculation.evaluate("１．５　ｋｍ　转　米"), "1500 m")
        XCTAssertEqual(QuickCalculation.evaluate("2 in in cm"), "5.08 cm")
        XCTAssertEqual(QuickCalculation.evaluate("2.54 cm to in"), "1 in")
        XCTAssertEqual(QuickCalculation.evaluate("1 Mile TO feet"), "5280 ft")
        XCTAssertEqual(QuickCalculation.evaluate("= 2.5 公里 → 米"), "2500 m")
    }

    func testAreaAndVolume() {
        XCTAssertEqual(QuickCalculation.evaluate("20 平方米换算成平方厘米"), "200000 cm²")
        XCTAssertEqual(QuickCalculation.evaluate("1 ft² in in²"), "144 in²")
        XCTAssertEqual(QuickCalculation.evaluate("10000 m2 to ha"), "1 ha")
        XCTAssertEqual(QuickCalculation.evaluate("1.2 L 转毫升"), "1200 mL")
        XCTAssertEqual(QuickCalculation.evaluate("1 立方米转升"), "1000 L")
        XCTAssertEqual(QuickCalculation.evaluate("3.785411784 liters to US gal"), "1 US gal")
    }

    func testMassAndPrecision() {
        XCTAssertEqual(QuickCalculation.evaluate("2.5 公斤换算成磅"), "5.5115565546 lb")
        XCTAssertEqual(QuickCalculation.evaluate("1 lb to g"), "453.59237 g")
        XCTAssertEqual(QuickCalculation.evaluate("1 pound in ounces"), "16 oz")
        XCTAssertEqual(QuickCalculation.evaluate("0.001 克转毫克"), "1 mg")
    }

    func testTemperatureUsesAbsoluteBounds() {
        XCTAssertEqual(QuickCalculation.evaluate("72°F to °C"), "22.2222222222 °C")
        XCTAssertEqual(QuickCalculation.evaluate("−４０℃ 转 ℉"), "-40 °F")
        XCTAssertEqual(QuickCalculation.evaluate("0 K to °C"), "-273.15 °C")
        XCTAssertEqual(QuickCalculation.evaluate("-459.67 华氏度转开尔文"), "0 K")
        XCTAssertEqual(QuickCalculation.evaluate("0 摄氏度转华氏度"), "32 °F")
        for value in ["-273.1501 °C to °F", "-459.68 °F to °C", "-1 K to °C"] {
            XCTAssertNil(QuickCalculation.evaluate(value), value)
        }
    }

    func testBinaryAndDecimalPrefixesRespectCase() {
        XCTAssertEqual(QuickCalculation.evaluate("1 GiB in MB"), "1073.741824 MB")
        XCTAssertEqual(QuickCalculation.evaluate("1 GB to MB"), "1000 MB")
        XCTAssertEqual(QuickCalculation.evaluate("8 Mb to MB"), "1 MB")
        XCTAssertEqual(QuickCalculation.evaluate("256 MiB 转 KiB"), "262144 KiB")
        XCTAssertEqual(QuickCalculation.evaluate("1 B 转比特"), "8 bit")
        XCTAssertEqual(QuickCalculation.evaluate("9007199254740993 B to bit"), "72057594037927944 bit")
        XCTAssertEqual(QuickCalculation.evaluate("1 bit to TB"), "0.000000000000125 TB")
    }

    func testPixelsAndArithmeticStayIndependent() {
        XCTAssertEqual(QuickCalculation.evaluate("2560px / 2"), "1280 px")
        XCTAssertEqual(QuickCalculation.evaluate("２５６０ 像素 ÷ ４"), "640 px")
        XCTAssertEqual(QuickCalculation.evaluate("512 px × 1.5"), "768 px")
        XCTAssertEqual(QuickCalculation.evaluate("2560 / 2"), "1280")
        XCTAssertEqual(QuickCalculation.evaluate("(16+8) in to ft"), "2 ft")
    }

    func testUncertainOrIncompleteQueriesFallBackToSearch() {
        for value in ["27", "27 in", "27 in cm", "27 to cm", "cm to in", "24in 6in", "unit converter",
                      "1 M to cm", "1 mb to MiB", "1 gb to GB", "1 G to B", "1 gal to L", "2.5 oz to L",
                      "1 mg to m", "10 cm² to cm", "1 MiB to MB to B", "1 inch to centimeters app",
                      "27px to cm", "1 px / 0", "24 px / 2 px", "2026-12-13", "3 in 1", "1Password",
                      "1,000 m to km", "1 000 m to km", "1e10 g to kg", String(repeating: "1", count: 39) + " kg to g"] {
            XCTAssertNil(QuickCalculation.evaluate(value), value)
        }
    }
}
