/**
 * [INPUT]: 合成算式、普通搜索词、日期与超出边界的输入。
 * [OUTPUT]: 验证十进制结果、运算顺序、中文输入和无效算式回退到搜索。
 * [POS]: 首页与启动器共用的计算规则测试。无需界面、应用清单或系统权限。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class QuickCalculationTests: XCTestCase {
    func testPrecedenceAndLeftAssociativity() {
        XCTAssertEqual(QuickCalculation.evaluate("2 + 3 * 4 - 5"), "9")
        XCTAssertEqual(QuickCalculation.evaluate("(2 + 3) * (4 - 5)"), "-5")
        XCTAssertEqual(QuickCalculation.evaluate("24 / 3 / 2"), "4")
        XCTAssertEqual(QuickCalculation.evaluate("10 - 3 - 2"), "5")
        XCTAssertEqual(QuickCalculation.evaluate(" = -(-3 + 1) * +4 "), "8")
        XCTAssertEqual(QuickCalculation.evaluate("2--3"), "5")
    }

    func testDecimalPointAndSignedValues() {
        XCTAssertEqual(QuickCalculation.evaluate("0.1+0.2"), "0.3")
        XCTAssertEqual(QuickCalculation.evaluate("-.05 * 20"), "-1")
        XCTAssertEqual(QuickCalculation.evaluate("0.30 - .3"), "0")
        XCTAssertEqual(QuickCalculation.evaluate("3 / -8"), "-0.375")
        XCTAssertEqual(QuickCalculation.evaluate("9007199254740992+1"), "9007199254740993")
    }

    func testChineseInputAndPercentAsFraction() {
        XCTAssertEqual(QuickCalculation.evaluate("＝（１２．５＋３．５）× ２ ÷４"), "8")
        XCTAssertEqual(QuickCalculation.evaluate("１２＊３／４－１"), "8")
        XCTAssertEqual(QuickCalculation.evaluate("２５％"), "0.25")
        XCTAssertEqual(QuickCalculation.evaluate("200×15%"), "30")
        XCTAssertEqual(QuickCalculation.evaluate("200 + 15%"), "200.15")
        XCTAssertEqual(QuickCalculation.evaluate("−(2 + 3)%"), "-0.05")
    }

    func testLeavesSearchTermsNumbersAndDatesAlone() {
        for text in ["", "  ", "12", "-3.5", "+4", "(5)", "=12", "App 2", "7-Zip", "C++",
                     "2026-12-13", "2026/12/13", "2026-1-2", "13/12/2026", "２０２６－１２－１３"] {
            XCTAssertNil(QuickCalculation.evaluate(text), text)
        }
    }

    func testRejectsPartialExpressionsAndInvalidArithmetic() {
        for text in ["=", "==1+2", "1 +", "2..5 + 1", ".+1", "3 4 + 5", "2(3+4)", "(1+2",
                     "1 + 2)", "2%%", "1/0", "9/(4-4)", "2***3", "1e10*2", "1+2;3", "sqrt(4)"] {
            XCTAssertNil(QuickCalculation.evaluate(text), text)
        }
    }

    func testExplicitCalculationOverridesDateAmbiguity() {
        XCTAssertEqual(QuickCalculation.evaluate("=2026-12-13"), "2001")
        XCTAssertEqual(QuickCalculation.evaluate("1000 - 20 - 10"), "970")
        XCTAssertEqual(QuickCalculation.evaluate("6400/32/4"), "50")
        XCTAssertNil(QuickCalculation.evaluate("2026/12/13"))
    }

    func testBoundsInputDepthAndDecimalRange() {
        func nested(_ depth: Int) -> String {
            String(repeating: "(", count: depth) + "1+2" + String(repeating: ")", count: depth)
        }
        XCTAssertEqual(QuickCalculation.evaluate(nested(16)), "3")
        XCTAssertNil(QuickCalculation.evaluate(nested(17)))
        XCTAssertNil(QuickCalculation.evaluate(String(repeating: "1+", count: 128) + "1"))
        XCTAssertNil(QuickCalculation.evaluate(String(repeating: "9", count: 39) + "+1"))
        let large = "1" + String(repeating: "0", count: 37)
        XCTAssertNil(QuickCalculation.evaluate(Array(repeating: large, count: 6).joined(separator: "*")))
    }
}
