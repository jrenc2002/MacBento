/**
 * [INPUT]: 使用合成正弦波、常量、交错缓冲和失效样本，不创建真实音频会话
 * [OUTPUT]: 验证声道顺序、频响、动态联动、跨块过渡、计量和并发换参
 * [POS]: 单独覆盖 AudioDSP 的 C 边界，测试不接触输入输出设备
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AudioDSP
import Foundation
import XCTest

private final class Synth: @unchecked Sendable {
    let processor: OpaquePointer
    let rate: Double

    init(rate: Double = 48_000) {
        self.rate = rate
        processor = MBProcessorCreate(rate)!
    }

    deinit { MBProcessorDestroy(processor) }

    var meters: MBMeters { MBProcessorMeters(processor) }

    func apply(_ configure: (inout MBParameters) -> Void) {
        var p = MBDefaultParameters()
        configure(&p)
        MBProcessorUpdate(processor, &p)
    }

    @discardableResult
    func render(_ left: [Float], _ right: [Float]) -> (l: [Float], r: [Float]) {
        precondition(left.count == right.count)
        var l = [Float](repeating: 0, count: left.count)
        var r = l
        MBProcessorRender(processor, left, right, 1, &l, &r, 1, UInt32(left.count))
        return (l, r)
    }

    @discardableResult
    func constant(_ left: Float, _ right: Float, frames: Int = 1024) -> (l: [Float], r: [Float]) {
        render(Array(repeating: left, count: frames), Array(repeating: right, count: frames))
    }

    func gain(at hz: Double) -> Float {
        let signal = (0..<4800).map { Float(0.1 * sin(2 * .pi * hz * Double($0) / rate)) }
        render(signal, signal)
        render(signal, signal)
        let m = meters
        return m.outputRMS / m.inputRMS
    }
}

final class AudioDSPTests: XCTestCase {
    func testInvalidRateAndStartupRamp() {
        for rate in [0.0, -1.0, .nan, .infinity, 1e9] {
            XCTAssertNil(MBProcessorCreate(rate))
        }
        let dsp = Synth()
        let ramp = dsp.constant(1, -1, frames: 240)
        XCTAssertEqual(ramp.l[0], 1.0 / 240, accuracy: 1e-6)
        XCTAssertEqual(ramp.r[119], -0.5, accuracy: 1e-6)
        XCTAssertEqual(ramp.l.last, 1)
        XCTAssertEqual(ramp.r.last, -1)
        let samples: [Float] = [0.25, 0, -0.7, 0.81, -0.123456, 0, 0.001]
        let flat = dsp.render(samples, samples)
        XCTAssertEqual(flat.l, samples)
        XCTAssertEqual(flat.r, samples)
        XCTAssertEqual(dsp.meters.frames, 247)
    }

    func testInterleavedInPlaceAndBlockMeters() {
        let dsp = Synth()
        dsp.constant(0, 0)
        dsp.apply { $0.volume = 0.5 }
        dsp.constant(0, 0)
        var samples: [Float] = [0.5, 0, -0.5, 0]
        samples.withUnsafeMutableBufferPointer {
            let l = $0.baseAddress!, r = l + 1
            MBProcessorRender(dsp.processor, l, r, 2, l, r, 2, 2)
        }
        XCTAssertEqual(samples, [0.25, 0, -0.25, 0])
        let m = dsp.meters
        XCTAssertEqual(m.inputPeak, 0.5)
        XCTAssertEqual(m.outputPeak, 0.25)
        XCTAssertEqual(m.inputRMS, sqrt(0.125), accuracy: 1e-6)
        XCTAssertEqual(m.outputRMS, sqrt(0.03125), accuracy: 1e-6)
        XCTAssertFalse(m.clipped)
        XCTAssertFalse(m.silent)
    }

    func testBypassRespectsVolumeAndBothMuteSources() {
        let dsp = Synth()
        dsp.apply {
            $0.bypass = true
            $0.invertLeft = true
            $0.preampDB = 24
            $0.volume = 0.5
            $0.muted = true
        }
        dsp.constant(1, 0)
        XCTAssertTrue(dsp.meters.silent)
        dsp.apply { $0.bypass = true; $0.preampDB = 24; $0.invertLeft = true; $0.volume = 0.5 }
        XCTAssertEqual(dsp.constant(1, 0, frames: 120).l.last!, 0.25, accuracy: 1e-6)
        XCTAssertEqual(dsp.constant(1, 0, frames: 120).l.last, 0.5)
        dsp.apply { $0.temporaryMute = true; $0.bypass = true }
        XCTAssertEqual(dsp.constant(1, 0).l.last, 0)
        dsp.constant(1, 0)
        XCTAssertTrue(dsp.meters.silent)
        dsp.apply { $0.volume = .nan }
        dsp.constant(1, 0)
        XCTAssertTrue(dsp.meters.silent)
    }

    func testPhysicalChannelTrimsFollowSwapping() {
        let dsp = Synth()
        dsp.apply {
            $0.swap = true
            $0.invertLeft = true
            $0.balance = 0.5
            $0.leftDB = -6.0206
            $0.rightDB = 6.0206
        }
        let x = dsp.constant(0.25, 0.5)
        XCTAssertEqual(x.l.last!, -0.125, accuracy: 1e-6)
        XCTAssertEqual(x.r.last!, 0.5, accuracy: 1e-6)
        dsp.apply { $0.mono = true; $0.invertRight = true }
        let mono = dsp.constant(0.25, 0.5)
        XCTAssertEqual(mono.l.last, 0.375)
        XCTAssertEqual(mono.r.last, -0.375)
        dsp.apply { $0.width = 2 }
        XCTAssertEqual(dsp.constant(0.5, -0.5).l.last!, 0.5, accuracy: 1e-6)
        XCTAssertEqual(dsp.meters.headroomDB, 6.0206, accuracy: 0.001)
    }

    func testIndependentEQBanksAndNyquistBypass() {
        let dsp = Synth()
        dsp.apply { $0.bassDB = -12; $0.eqDB.5 = -12 }
        XCTAssertLessThan(dsp.gain(at: 30), 0.3)
        XCTAssertGreaterThan(dsp.gain(at: 1000), 0.98)
        dsp.apply { $0.bassDB = -12; $0.eqDB.5 = -12; $0.tenBand = true }
        XCTAssertGreaterThan(dsp.gain(at: 30), 0.98)
        XCTAssertEqual(dsp.gain(at: 1000), 0.2512, accuracy: 0.001)
        let lowRate = Synth(rate: 8000)
        lowRate.apply { $0.tenBand = true; $0.eqDB.9 = 12; $0.highPassHz = 4000; $0.notchHz = 7000 }
        XCTAssertEqual(lowRate.gain(at: 500), 1)
        XCTAssertEqual(lowRate.meters.headroomDB, 0)
    }

    func testFrequencyFiltersLoudnessAndAutomaticHeadroom() {
        let dsp = Synth()
        dsp.apply { $0.highPassHz = 500 }
        XCTAssertLessThan(dsp.gain(at: 50), 0.02)
        dsp.apply { $0.lowPassHz = 500 }
        XCTAssertLessThan(dsp.gain(at: 5000), 0.02)
        dsp.apply { $0.notchHz = 1000; $0.notchQ = 8 }
        XCTAssertLessThan(dsp.gain(at: 1000), 0.01)
        XCTAssertGreaterThan(dsp.gain(at: 4000), 0.98)
        dsp.apply { $0.bassBoostDB = 6; $0.trebleDB = 6 }
        XCTAssertLessThan(dsp.gain(at: 1000), 0.51)
        XCTAssertEqual(dsp.meters.headroomDB, 6, accuracy: 0.1)
        dsp.apply { $0.loudness = true; $0.logicalVolume = -1 }
        XCTAssertEqual(dsp.gain(at: 1000), 1)
        dsp.apply { $0.loudness = true; $0.logicalVolume = 0.5 }
        XCTAssertLessThan(dsp.gain(at: 1000), 0.65)
        XCTAssertEqual(dsp.meters.headroomDB, 4.5, accuracy: 0.1)
    }

    func testLinkedCompressorAndGatePrecedeMainVolume() {
        let dsp = Synth()
        dsp.apply {
            $0.volume = 0.1
            $0.compressor = true
            $0.compressorThresholdDB = -20
            $0.ratio = 2
            $0.attackMS = 0.1
        }
        let limited = dsp.constant(1, 0.25)
        XCTAssertEqual(limited.l.last!, 0.03162, accuracy: 0.0001)
        XCTAssertEqual(limited.r.last!, 0.007905, accuracy: 0.0001)
        dsp.apply {
            $0.gate = true
            $0.gateThresholdDB = -20
            $0.gateHoldMS = 10
            $0.gateAttackMS = 0.1
            $0.gateReleaseMS = 1
            $0.volume = 0.1
        }
        XCTAssertEqual(dsp.constant(1, 0.02).r.last!, 0.002, accuracy: 1e-6)
        XCTAssertEqual(dsp.constant(0, 0.02, frames: 480).r.last!, 0.002, accuracy: 1e-6)
        XCTAssertEqual(dsp.constant(0, 0.02).r.last!, 0.000002, accuracy: 1e-7)
    }

    func testFiniteProtectionAndPersistentClipWarning() {
        let dsp = Synth()
        dsp.constant(0, 0)
        let output = dsp.render([.nan, .infinity, -.infinity, 2, -2], [0, -1, 1, 0.3, 0])
        XCTAssertEqual(output.l, [0, 0, 0, 1, -1])
        XCTAssertEqual(output.r, [0, -1, 1, 0.3, 0])
        dsp.constant(0, 0)
        XCTAssertTrue(dsp.meters.clipped)
        MBProcessorClearClip(dsp.processor)
        XCTAssertFalse(dsp.meters.clipped)
        dsp.apply { $0.preampDB = 6; $0.softClip = true }
        let soft = dsp.constant(1, -1)
        XCTAssertTrue(dsp.meters.clipped)
        XCTAssertLessThan(soft.l.last!, 1)
        XCTAssertGreaterThan(soft.l.last!, 0.9)
        XCTAssertEqual(soft.l.last!, -soft.r.last!)
    }

    func testConcurrentUpdatesAndMeterReads() {
        let dsp = Synth()
        DispatchQueue.concurrentPerform(iterations: 3) { worker in
            for i in 0..<500 {
                switch worker {
                case 0:
                    dsp.apply { $0.volume = Float(i % 11) / 10; $0.width = Float(i % 3) }
                case 1:
                    dsp.constant(0.5, -0.75, frames: 64)
                default:
                    let m = dsp.meters
                    XCTAssertLessThanOrEqual(m.outputRMS, m.outputPeak)
                    XCTAssertEqual(m.frames % 64, 0)
                }
            }
        }
        XCTAssertEqual(dsp.meters.frames, 32_000)
        dsp.apply { $0.volume = 0.25 }
        dsp.constant(0, 0)
        XCTAssertEqual(dsp.constant(1, 1).l.last, 0.25)
    }
}
