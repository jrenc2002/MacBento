/**
 * [INPUT]: 用合成的 Core Audio 属性位模式模拟设备读数
 * [OUTPUT]: 验证音量边界、平衡中点和失效读数，不写入真实输出
 * [POS]: 在无声卡的构建机上覆盖音频属性转换
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import XCTest
@testable import OpenBetterDisplay

final class AudioTests: XCTestCase {
    func testPreservesAudioLevelsAndBalanceCenter() throws {
        for value in [0.0, 0.125, 0.5, 0.8, 1.0] {
            let bits = try XCTUnwrap(AudioLevel.encode(value))
            XCTAssertEqual(try XCTUnwrap(AudioLevel.decode(bits)), value, accuracy: 0.000001)
        }
    }

    func testShortcutStepsClampAtLimits() {
        XCTAssertEqual(AudioLevel.encode(-0.0625), Float(0).bitPattern)
        XCTAssertEqual(AudioLevel.encode(1.0625), Float(1).bitPattern)
    }

    func testRejectsCorruptReadingsAndNonFiniteWrites() {
        for value in [Float.nan, .infinity, -.infinity, -0.1, 1.1] {
            XCTAssertNil(AudioLevel.decode(value.bitPattern))
        }
        for value in [Double.nan, .infinity, -.infinity] {
            XCTAssertNil(AudioLevel.encode(value))
        }
    }
}
