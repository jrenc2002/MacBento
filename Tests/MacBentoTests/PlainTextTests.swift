/**
 * [INPUT]: 内存中的中英文、组合表情、混合行尾、长文和模拟剪贴板接口。
 * [OUTPUT]: 验证字符与行数、逐行转换、纯文本读写、过期预览和任务取消。
 * [POS]: TextScan 的纯文本离线测试。不打开界面，不读写真实剪贴板。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import XCTest
@testable import MacBento

final class PlainTextTests: XCTestCase {
    private let worker = PlainTextActions()

    func testCountsGraphemesAndLogicalLines() throws {
        let text = "中文 \r\n\r\n👩🏽‍💻\u{2028}e\u{301}\n"
        XCTAssertEqual(try PlainTextCounts.count(text), PlainTextCounts(characters: 4, lines: 4))
        XCTAssertEqual(try PlainTextCounts.count(""), PlainTextCounts())
        XCTAssertEqual(try PlainTextCounts.count("\r\n\r\n"), PlainTextCounts(characters: 0, lines: 2))
        XCTAssertEqual(try PlainTextCounts.count("　\t "), PlainTextCounts(characters: 0, lines: 1))
    }

    func testTrimAndDropBlankKeepOriginalLineSeparators() async throws {
        let input = " \t文  字　\r\n\t　\r\n Apple  🍏  \n"
        let trimmed = try await worker.preview(input, using: .trim)
        XCTAssertEqual(trimmed.text, "文  字\r\n\r\nApple  🍏\n")
        let nonempty = try await worker.preview(input, using: .removeBlank)
        XCTAssertEqual(nonempty.text, " \t文  字　\r\n Apple  🍏  \n")
        let mixed = try await worker.preview("甲\r乙\n丙\u{2028}丁", using: .trim)
        XCTAssertEqual(mixed.text, "甲\r乙\n丙\u{2028}丁")
        let empty = try await worker.preview(" \r\n\t\n　", using: .removeBlank)
        XCTAssertTrue(empty.text.isEmpty)
        XCTAssertEqual(empty.after.lines, 0)
    }

    func testUniquePreservesFirstOccurrenceAndFinalBreak() async throws {
        let result = try await worker.preview("甲\r\nB\r\n甲\r\nb\r\nB \r\nB\r\n", using: .unique)
        XCTAssertEqual(result.text, "甲\r\nB\r\nb\r\nB \r\n")
        let withoutFinalBreak = try await worker.preview("甲\n乙\n甲", using: .unique)
        XCTAssertEqual(withoutFinalBreak.text, "甲\n乙")
        let blanks = try await worker.preview("\n\n文字\n\n", using: .unique)
        XCTAssertEqual(blanks.text, "\n文字\n")
    }

    func testJoinWrappedChineseAndEnglishWithoutSplittingEmoji() async throws {
        let input = " 中文 \r\n 换行\n\n👨‍👩‍👧‍👦\rHello\nworld\n!\n"
        let result = try await worker.preview(input, using: .join)
        XCTAssertEqual(result.text, "中文换行👨‍👩‍👧‍👦Hello world!")
        XCTAssertEqual(result.after.lines, 1)
    }

    func testCaseConversionsRecountExpandedCharacters() async throws {
        let upper = try await worker.preview("straße\r\n中文", using: .upper)
        XCTAssertEqual(upper.text, "STRASSE\r\n中文")
        XCTAssertEqual(upper.after.characters, upper.before.characters + 1)
        let lower = try await worker.preview("MacBento 123\n中文", using: .lower)
        XCTAssertEqual(lower.text, "macbento 123\n中文")
    }

    func testExplicitPlainTextPasteAndCopyOnly() async throws {
        let original = "  <b>文字</b>\r\n👋🏽\t"
        let formats: [NSPasteboard.PasteboardType: String] = [
            .html: "<b>另一个表示</b>", .rtf: "{\\rtf1 Rich}", .string: original,
            .fileURL: "file:///test.txt"
        ]
        var draft = PlainTextDraft()
        var reads: [NSPasteboard.PasteboardType] = []
        draft.paste { type in
            reads.append(type)
            return formats[type]
        }
        XCTAssertEqual(reads, [.string])
        XCTAssertEqual(draft.source, original)
        let result = try await worker.preview(draft.source, using: draft.action)
        draft.accept(result, revision: draft.revision)
        draft.copy { text, type in
            XCTAssertEqual(type, .string)
            XCTAssertEqual(Array(text.utf8), Array(original.utf8))
            return true
        }
        XCTAssertTrue(draft.copied)
        draft.paste { _ in nil }
        XCTAssertNotNil(draft.error)
        XCTAssertEqual(draft.source, original)
        XCTAssertEqual(draft.preview?.text, original)
        draft.paste { _ in "" }
        XCTAssertEqual(draft.source, original)
        draft.copy { _, _ in false }
        XCTAssertFalse(draft.copied)
        XCTAssertNotNil(draft.error)
    }

    func testSupersededPreviewCannotBeCopied() async throws {
        var draft = PlainTextDraft()
        draft.source = "  A  "
        let oldRevision = draft.revision
        let oldResult = try await worker.preview(draft.source, using: .plain)
        draft.action = .trim
        draft.accept(oldResult, revision: oldRevision)
        XCTAssertNil(draft.preview)
        draft.copy { _, _ in XCTFail("不应复制旧预览"); return false }
        let current = try await worker.preview(draft.source, using: .trim)
        draft.accept(current, revision: draft.revision)
        XCTAssertEqual(draft.preview?.text, "A")
        XCTAssertEqual(draft.source, "  A  ")
        draft.source = ""
        draft.copy { _, _ in XCTFail("空内容不应覆盖剪贴板"); return false }
    }

    func testLongTextKeepsOneCopyOfRepeatedRows() async throws {
        let count = 15_000
        let row = "重复文本 👨‍👩‍👧‍👦\r\n"
        let input = String(repeating: row, count: count) + "结尾"
        let result = try await worker.preview(input, using: .unique)
        XCTAssertEqual(result.before, PlainTextCounts(characters: 5 * count + 2, lines: count + 1))
        XCTAssertEqual(result.after, PlainTextCounts(characters: 7, lines: 2))
        XCTAssertEqual(result.text, row + "结尾")
    }

    func testCancelledConversionStopsBeforeReturningText() async {
        let work = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await self.worker.preview("原文", using: .unique)
        }
        do {
            _ = try await work.value
            XCTFail("取消后不应交付预览")
        } catch { XCTAssertTrue(error is CancellationError) }
    }
}
