/**
 * [INPUT]: 内存中的 JSON、URL 组件、Base64 字符串与替身剪贴板。
 * [OUTPUT]: 验证词法保真、错误定位、输入输出上限、取消与旧预览失效。
 * [POS]: TextScan 的纯文本转换回归。不打开窗口，不读写真实剪贴板。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import MacBento

final class TextCodecTests: XCTestCase {
    private let worker = PlainTextActions()

    func testJSONRoundTripPreservesDuplicateKeysNumbersAndEscapes() async throws {
        let compact = #"{"z":-0.10E+05,"z":12345678901234567890123456789012345678901234567890,"a":["\uD83C\uDF4F 中文  \n\/\\\"",null,true,false,{},[]]}"#
        let spaced = " \t" + compact + "\r\n "
        let checked = try await worker.preview(spaced, using: .jsonCheck)
        XCTAssertEqual(Array(checked.text.utf8), Array(spaced.utf8))
        let pretty = try await worker.preview(spaced, using: .jsonPretty)
        XCTAssertEqual(pretty.text, #"""
        {
          "z": -0.10E+05,
          "z": 12345678901234567890123456789012345678901234567890,
          "a": [
            "\uD83C\uDF4F 中文  \n\/\\\"",
            null,
            true,
            false,
            {},
            []
          ]
        }
        """#)
        let result = try await worker.preview(pretty.text, using: .jsonCompact)
        XCTAssertEqual(Array(result.text.utf8), Array(compact.utf8))
        XCTAssertEqual(result.after.lines, 1)
        XCTAssertEqual(result.before, pretty.after)
    }

    func testJSONScalarAndContainerSpellingsAreNotReencoded() async throws {
        for input in ["0", "1.2e-9999", "-0", "false", "true", "null", "\"e\u{301}\"",
                      #""\b\t\f\n\r\\\/\"""#, "[\"{} ,  : [] \",{\"🍏\":0}]"] {
            let pretty = try await worker.preview(input, using: .jsonPretty)
            let result = try await worker.preview(pretty.text, using: .jsonCompact)
            XCTAssertEqual(Array(result.text.utf8), Array(input.utf8))
        }
    }

    func testJSONRejectsInvalidTokensAndReportsCharacterPosition() async throws {
        let invalid = ["", " ", "[] f", "false true", "[,]", "[0,]", "[1 2]", "[1}", "{", "{x:1}",
                       #"{"x":}"#, #"{"x":0,}"#, #"{"x" 2}"#, "\"\t\"", "\"\n\"", #""\x01""#, #""\u202""#,
                       #""\uDEAD""#, #""\uD800x""#, #""\uD800\u1234""#, #""\ud800\u""#, "/*a*/{}", "01",
                       "-", "-.2", "1.", "1e", "1.e1", ".1", "+0", "NaN", "1E+z", "1\u{A0}", "nulX", "\""]
        for input in invalid {
            do {
                _ = try await worker.preview(input, using: .jsonCompact)
                XCTFail("非法输入不应成功 \(input)")
            } catch {
                XCTAssertTrue(error.localizedDescription.contains("行"), "\(input) \(error)")
            }
        }
        do {
            _ = try await worker.preview("{\r\n  \"🍏\": [0,]}", using: .jsonCheck)
            XCTFail("末尾逗号不应通过")
        } catch { XCTAssertTrue(error.localizedDescription.contains("第 2 行第 11 列"), "\(error)") }
    }

    func testURLComponentEncodesDelimitersAndDoesNotInterpretPlusAsSpace() async throws {
        let original = "A~_.-/?#&= +%中"
        let encoded = try await worker.preview(original, using: .urlEncode)
        XCTAssertEqual(encoded.text, "A~_.-%2F%3F%23%26%3D%20%2B%25%E4%B8%AD")
        let decoded = try await worker.preview(encoded.text + "+%2b", using: .urlDecode)
        XCTAssertEqual(decoded.text, original + "++")
    }

    func testBase64PreservesUTF8AndLineEndings() async throws {
        let original = "中文 🍏\r\ne\u{301}"
        let encoded = try await worker.preview(original, using: .base64Encode)
        XCTAssertEqual(encoded.text, Data(original.utf8).base64EncodedString())
        let decoded = try await worker.preview(encoded.text, using: .base64Decode)
        XCTAssertEqual(Array(decoded.text.utf8), Array(original.utf8))
    }

    func testInvalidEncodingsAndNonUTF8AreNeverCopied() async throws {
        let invalid: [(PlainTextAction, String)] = [
            (.urlDecode, "%"), (.urlDecode, "A%0G"), (.urlDecode, "%FE"), (.urlDecode, "%c0%af"),
            (.base64Decode, "YQ"), (.base64Decode, "YR=="), (.base64Decode, "A==="),
            (.base64Decode, "/w=="), (.base64Decode, "YQ==\n"), (.jsonPretty, "{]")
        ]
        for (action, input) in invalid {
            var draft = PlainTextDraft()
            draft.source = input
            let revision = draft.revision
            let prior = try await worker.preview(input, using: .plain)
            draft.accept(prior, revision: revision)
            draft.action = action
            do {
                _ = try await worker.preview(input, using: action)
                XCTFail("非法输入不应成功")
            } catch {
                draft.reject(error.localizedDescription, revision: draft.revision)
                XCTAssertFalse(try XCTUnwrap(draft.error).isEmpty)
                XCTAssertNil(draft.preview)
                draft.copy { _, _ in XCTFail("错误结果不可复制"); return false }
                let rejected = draft.revision
                draft.action = .plain
                draft.accept(prior, revision: draft.revision)
                draft.reject("过期", revision: rejected)
                XCTAssertNil(draft.error)
                XCTAssertEqual(draft.preview?.text, input)
            }
        }
    }

    func testByteLimitBoundsInputAndExpandedOutputAndDepth() async throws {
        let large = String(repeating: " ", count: 1_048_577)
        let nested = String(repeating: "[", count: 129) + String(repeating: "]", count: 129)
        let many = String(repeating: "[", count: 100) + String(repeating: "0,", count: 6_000)
            + "0" + String(repeating: "]", count: 100)
        let oversized: [(PlainTextAction, String)] = [
            (.jsonCheck, large + "0"), (.urlEncode, String(large.prefix(400_000))),
            (.base64Encode, String(large.prefix(850_000))), (.jsonPretty, many), (.jsonCompact, nested)
        ]
        for (action, source) in oversized {
            do {
                _ = try await worker.preview(source, using: action)
                XCTFail("超过上限不应成功")
            } catch { XCTAssertTrue(error.localizedDescription.contains("上限"), "\(error)") }
        }
        let compact = try await worker.preview(many, using: .jsonCompact)
        XCTAssertEqual(compact.text, many)
    }

    func testCancellationNeverDeliversCodecs() async {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await self.worker.preview("[1]", using: .jsonPretty)
        }
        do {
            _ = try await task.value
            XCTFail("取消后不应交付预览")
        } catch { XCTAssertTrue(error is CancellationError) }
    }
}
