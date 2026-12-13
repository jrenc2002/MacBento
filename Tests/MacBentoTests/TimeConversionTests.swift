/**
 * [INPUT]: 合成时间戳、日期、明确偏移量和固定时区。普通搜索与算式作为对照。
 * [OUTPUT]: 验证共用搜索入口的时间换算、默认复制值和无效输入回退。
 * [POS]: Launcher 的离线时间测试。仅比较文本，不读取剪贴板或修改系统时区。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class TimeConversionTests: XCTestCase {
    private let east = TimeZone(secondsFromGMT: 8 * 3600)!

    func testEpochAndMillisecondsRenderLocalUTCAndBothScales() throws {
        let epoch = try XCTUnwrap(TimeConversion.parse("时间戳 0", localTimeZone: east))
        XCTAssertEqual(epoch.local, "1970-01-01 08:00:00 +08:00")
        XCTAssertEqual(epoch.utc, "1970-01-01T00:00:00Z")
        XCTAssertEqual(epoch.seconds, "0")
        XCTAssertEqual(epoch.milliseconds, "0")
        XCTAssertEqual(epoch.value, epoch.local)
        let value = try XCTUnwrap(TimeConversion.parse("time 1704067200123", localTimeZone: east))
        XCTAssertEqual(value.local, "2024-01-01 08:00:00.123 +08:00")
        XCTAssertEqual(value.utc, "2024-01-01T00:00:00.123Z")
        XCTAssertEqual(value.seconds, "1704067200.123")
        XCTAssertEqual(value.milliseconds, "1704067200123")
        for input in [value.local, value.utc, value.seconds, value.milliseconds] {
            XCTAssertEqual(TimeConversion.parse("time " + input, localTimeZone: east)?.utc, value.utc)
        }
    }

    func testSignedSubsecondValuesUsePreviousSecond() throws {
        for text in ["时间 -1毫秒", "unix -1 ms", "time -0.001s", "time -0.001"] {
            let value = try XCTUnwrap(TimeConversion.parse(text, localTimeZone: east), text)
            XCTAssertEqual(value.utc, "1969-12-31T23:59:59.999Z")
            XCTAssertEqual(value.seconds, "-0.001")
            XCTAssertEqual(value.milliseconds, "-1")
        }
        XCTAssertEqual(TimeConversion.parse("时间 -1 秒", localTimeZone: east)?.utc, "1969-12-31T23:59:59Z")
        XCTAssertEqual(TimeConversion.parse("time 123456789012ms", localTimeZone: east)?.seconds, "123456789.012")
    }

    func testLocalDateAndExplicitOffset() {
        XCTAssertEqual(TimeConversion.parse("时间 2024-01-01 08:00:00", localTimeZone: east)?.value, "1704067200")
        XCTAssertEqual(TimeConversion.parse("时间 1970-01-01 08:00:00.1", localTimeZone: east)?.value, "100")
        XCTAssertEqual(TimeConversion.parse("time 1969-12-31T18:30:00-05:30", localTimeZone: east)?.value, "0")
        XCTAssertEqual(TimeConversion.parse("time 2024-02-29 08:00:00", localTimeZone: east)?.utc, "2024-02-29T00:00:00Z")
        XCTAssertEqual(QuickCalculation.evaluate("ＴＩＭＥ　１９７０－０１－０１Ｔ００：００：００Ｚ"), "0")
    }

    func testDaylightSavingTransitionsRequireExplicitOffsetWhenAmbiguous() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        XCTAssertNil(TimeConversion.parse("时间 2024-03-10 02:30:00", localTimeZone: zone))
        XCTAssertNil(TimeConversion.parse("时间 2024-11-03 01:30:00", localTimeZone: zone))
        XCTAssertEqual(TimeConversion.parse("时间 2024-11-03T01:30:00-07:00", localTimeZone: zone)?.utc, "2024-11-03T08:30:00Z")
        XCTAssertEqual(TimeConversion.parse("时间 2024-11-03T01:30:00-08:00", localTimeZone: zone)?.utc, "2024-11-03T09:30:00Z")
    }

    func testHistoricalOffsetsPreserveSecondsWhenCopiedBack() throws {
        let zone = try XCTUnwrap(TimeZone(secondsFromGMT: 8 * 3600 + 5 * 60 + 43))
        let time = try XCTUnwrap(TimeConversion.parse("time -3000000000", localTimeZone: zone))
        XCTAssertTrue(time.local.hasSuffix("+08:05:43"))
        XCTAssertEqual(TimeConversion.parse("时间 " + time.local, localTimeZone: zone)?.utc, time.utc)
        XCTAssertEqual(QuickCalculation.evaluate("time 1970-01-01T00:00:00-00:01:30"), "90")
        for offset in ["+00:60:00", "-01:30:60", "+08:30:4", "+08:00:01:30", "+18:00:01"] {
            XCTAssertNil(QuickCalculation.evaluate("time 1970-01-01T00:00:00" + offset), offset)
        }
    }

    func testRejectsInvalidOrPartialValues() {
        for text in ["2023-02-29 12:00:00", "2024-02-30 12:00:00", "2024-01-02T24:00:00Z",
                     "2024-01-02T00:60:00Z", "2024-01-02T00:00:60Z", "2024-01-02T00:00:00+05:60",
                     "2024-01-02T00:00:00+24:00", "2024-01-02T00:00:00.0001Z", "2024-01-02",
                     "1704067200123.1ms", "1.2345", "1+2", "13800000000", "123456789012",
                     "1704067200 app", "1e10", "999999999999999ms", String(repeating: "1", count: 260)] {
            XCTAssertNil(QuickCalculation.evaluate("time " + text), text)
        }
    }

    func testPrefixedISODateReturnsLosslessTimestamp() {
        XCTAssertEqual(QuickCalculation.evaluate("时间 1970-01-01T00:00:00Z"), "0")
        XCTAssertEqual(QuickCalculation.evaluate("time 2024-01-01T08:00:00.123+08:00"), "1704067200123")
        XCTAssertEqual(QuickCalculation.evaluate("UNIX 1969-12-31T23:59:59.999Z"), "-1")
    }

    func testLeavesSearchAndOtherCalculationsAlone() {
        for query in ["时间", "Time Machine 2", "Unix 101.app", "Timer 1234", "1704067200", "1704067200123",
                      "13800000000", "+8613800000000", "2024-01-01", "2024-01-01T00:00:00Z", "时间 2+3"] {
            XCTAssertNil(QuickCalculation.evaluate(query), query)
        }
        XCTAssertEqual(QuickCalculation.evaluate("=2024-01-01"), "2022")
        XCTAssertEqual(QuickCalculation.evaluate("10+2"), "12")
        XCTAssertEqual(QuickCalculation.evaluate("1 km to m"), "1000 m")
    }
}
