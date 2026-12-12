/**
 * [INPUT]: 合成设备编号、双声道格式与内存音频块。直接调用 AudioDSP 的 C 回调。
 * [OUTPUT]: 验证私有路由、输入隔离、声道布局、空块等待、缓冲故障和回调停用与重建。
 * [POS]: Audio 传输层的离线测试。不会创建系统 tap、接触硬件或请求权限。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AudioDSP
import CoreAudio
import XCTest
@testable import MacBento

final class AudioSessionTests: XCTestCase {
    func testCompositionPinsOneOutputAndOneTapWithClockCorrection() throws {
        let plan = AudioSessionPlan(uid: "speaker", tapUID: "tap")
        let second = AudioSessionPlan(uid: "speaker", tapUID: "tap")
        XCTAssertNotEqual(plan.aggregateUID, second.aggregateUID)
        XCTAssertTrue(plan.aggregateUID.hasPrefix(SoftwareAudioSession.aggregateUIDPrefix))
        let config = plan.composition
        XCTAssertEqual(config[kAudioAggregateDeviceIsPrivateKey] as? Bool, true)
        XCTAssertEqual(config[kAudioAggregateDeviceIsStackedKey] as? Bool, false)
        XCTAssertEqual(config[kAudioAggregateDeviceMainSubDeviceKey] as? String, "speaker")
        let devices = try XCTUnwrap(config[kAudioAggregateDeviceSubDeviceListKey] as? [[String: Any]])
        XCTAssertEqual(devices.count, 1)
        XCTAssertEqual(devices.first?[kAudioSubDeviceUIDKey] as? String, "speaker")
        XCTAssertEqual(devices.first?[kAudioSubDeviceInputChannelsKey] as? Int, 0)
        XCTAssertEqual(devices.first?[kAudioSubDeviceOutputChannelsKey] as? Int, 2)
        let taps = try XCTUnwrap(config[kAudioAggregateDeviceTapListKey] as? [[String: Any]])
        XCTAssertEqual(taps.count, 1)
        XCTAssertEqual(taps.first?[kAudioSubTapUIDKey] as? String, "tap")
        XCTAssertEqual(taps.first?[kAudioSubTapDriftCompensationKey] as? Bool, true)
    }

    func testRejectsMicrophoneExtraOutputsAndChangedChannelOrder() throws {
        let target = AudioSessionPlan.target
        XCTAssertEqual(try target([], [12], [1, 2]), 12)
        XCTAssertThrowsError(try target([10], [12], [1, 2]))
        XCTAssertThrowsError(try target([], [12, 13], [1, 2]))
        XCTAssertThrowsError(try target([], [0], [1, 2]))
        XCTAssertThrowsError(try target([], [12], [2, 1]))
        XCTAssertThrowsError(try target([], [], []))
    }

    func testAggregateRejectsForeignInputsOutputsAndClock() throws {
        let plan = AudioSessionPlan(uid: "speaker", tapUID: "tap")
        let verify = plan.verify
        XCTAssertNoThrow(try verify(["speaker"], "speaker", ["tap"], [31], [32]))
        XCTAssertThrowsError(try verify(["speaker", "mic"], "speaker", ["tap"], [31], [32]))
        XCTAssertThrowsError(try verify(["speaker"], "speaker", ["tap"], [31, 33], [32]))
        XCTAssertThrowsError(try verify(["speaker"], "speaker", ["other"], [31], [32]))
        XCTAssertThrowsError(try verify(["speaker"], "speaker", [], [31], [32]))
        XCTAssertThrowsError(try verify(["speaker"], "clock", ["tap"], [31], [32]))
        XCTAssertThrowsError(try verify(["speaker"], "speaker", ["tap"], [32], [32]))
        XCTAssertThrowsError(try verify(["speaker"], "speaker", ["tap"], [31], []))
    }

    func testFloatStereoRejectsWrongSampleRepresentationAndStride() throws {
        let source = AudioStreamBasicDescription(
            mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagsNativeFloatPacked,
            mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8,
            mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0
        )
        XCTAssertFalse(try StereoFormat(source).planar)
        var planar = source
        planar.mFormatFlags |= kAudioFormatFlagIsNonInterleaved
        XCTAssertThrowsError(try StereoFormat(planar))
        planar.mBytesPerFrame = 4
        planar.mBytesPerPacket = 4
        XCTAssertTrue(try StereoFormat(planar).planar)
        let invalid: [(inout AudioStreamBasicDescription) -> Void] = [
            { $0.mFormatID = kAudioFormatMPEG4AAC },
            { $0.mChannelsPerFrame = 1 }, { $0.mChannelsPerFrame = 6 },
            { $0.mFormatFlags = kAudioFormatFlagIsSignedInteger },
            { $0.mFormatFlags |= kAudioFormatFlagIsBigEndian },
            { $0.mBitsPerChannel = 24 }, { $0.mSampleRate = .nan },
            { $0.mBytesPerPacket = 4 }, { $0.mFramesPerPacket = 2 }
        ]
        for mutate in invalid {
            var broken = source
            mutate(&broken)
            XCTAssertThrowsError(try StereoFormat(broken))
        }
    }

    func testCallbackPreservesLeftAndRightAcrossAllLayouts() throws {
        for inputPlanar in [true, false] {
            for outputPlanar in [true, false] {
                let pipe = try SyntheticCallback(inputPlanar: inputPlanar, outputPlanar: outputPlanar)
                pipe.render()
                XCTAssertFalse(MBRenderFailed(pipe.context))
                XCTAssertEqual(MBProcessorMeters(pipe.processor).frames, UInt64(SyntheticBlock.frames))
                // 首块包含增益淡入，只核对淡入完成后的左右声道。
                XCTAssertEqual(pipe.output.sample(channel: 0), 0.125, accuracy: 0.0001)
                XCTAssertEqual(pipe.output.sample(channel: 1), -0.5, accuracy: 0.0001)
            }
        }
    }

    func testWaitingForFirstAudioBlockDoesNotFail() throws {
        let pipe = try SyntheticCallback(inputPlanar: true, outputPlanar: false)
        let original = Array(pipe.input.list)
        for index in original.indices {
            pipe.input.list[index].mDataByteSize = 0
            pipe.input.list[index].mData = nil
        }
        pipe.render()
        XCTAssertFalse(MBRenderFailed(pipe.context))
        XCTAssertEqual(MBProcessorMeters(pipe.processor).frames, 0)
        for index in original.indices { pipe.input.list[index] = original[index] }
        pipe.render()
        XCTAssertGreaterThan(MBProcessorMeters(pipe.processor).frames, 0)
    }

    func testStopRejectsLateAudioEvenIfTheDriverHasNotUnregistered() throws {
        let pipe = try SyntheticCallback(inputPlanar: false, outputPlanar: true)
        MBRenderDisable(pipe.context)
        MBRenderDisable(pipe.context)
        pipe.render()
        XCTAssertFalse(MBRenderFailed(pipe.context))
        XCTAssertEqual(MBProcessorMeters(pipe.processor).frames, 0)
        XCTAssertEqual(pipe.output.sample(channel: 0), 0)
    }

    func testCallbackRefusesInvalidBufferAndStaysStoppedUntilRecreated() throws {
        let invalid: [(SyntheticCallback) -> Void] = [
            { $0.input.list[0].mDataByteSize -= 1 },
            { $0.input.list[1].mDataByteSize -= 4 },
            { $0.input.list[0].mData = nil },
            { $0.input.list[1].mData = $0.input.list[0].mData },
            { $0.output.list[0].mNumberChannels = 1 },
            { $0.output.list[0].mDataByteSize -= 8 },
            { $0.output.list[0].mData = nil }
        ]
        for mutate in invalid {
            let pipe = try SyntheticCallback(inputPlanar: true, outputPlanar: false)
            let input = Array(pipe.input.list)
            let output = Array(pipe.output.list)
            mutate(pipe)
            pipe.render()
            XCTAssertTrue(MBRenderFailed(pipe.context))
            for index in input.indices { pipe.input.list[index] = input[index] }
            for index in output.indices { pipe.output.list[index] = output[index] }
            pipe.render()
            XCTAssertEqual(MBProcessorMeters(pipe.processor).frames, 0)
            XCTAssertEqual(pipe.output.sample(channel: 1), 0)
        }
        let restarted = try SyntheticCallback(inputPlanar: true, outputPlanar: false)
        restarted.render()
        XCTAssertFalse(MBRenderFailed(restarted.context))
        XCTAssertGreaterThan(MBProcessorMeters(restarted.processor).frames, 0)
    }
}

// MARK: - 合成块独立持有内存，测试可以安全破坏缓冲描述。
private final class SyntheticBlock {
    static let frames = 512
    let list: UnsafeMutableAudioBufferListPointer
    private let samples: UnsafeMutablePointer<Float>
    private let planar: Bool

    init(planar: Bool, source: Bool) {
        self.planar = planar
        let channels = planar ? 1 : 2
        let count = planar ? 2 : 1
        samples = .allocate(capacity: 2 * Self.frames)
        samples.initialize(repeating: 0, count: 2 * Self.frames)
        list = AudioBufferList.allocate(maximumBuffers: count)
        list.unsafeMutablePointer.pointee.mNumberBuffers = UInt32(count)
        for index in 0..<count {
            list[index] = AudioBuffer(mNumberChannels: UInt32(channels),
                                      mDataByteSize: UInt32(channels * Self.frames * MemoryLayout<Float>.size),
                                      mData: samples.advanced(by: index * Self.frames))
        }
        if source {
            for i in 0..<Self.frames {
                samples[offset(channel: 0, frame: i)] = 0.125
                samples[offset(channel: 1, frame: i)] = -0.5
            }
        }
    }

    private func offset(channel: Int, frame: Int) -> Int {
        planar ? channel * Self.frames + frame : frame * 2 + channel
    }

    func sample(channel: Int) -> Float { samples[offset(channel: channel, frame: Self.frames - 1)] }

    deinit {
        samples.deinitialize(count: 2 * Self.frames)
        samples.deallocate()
        list.unsafeMutablePointer.deallocate()
    }
}

private final class SyntheticCallback {
    let processor, context: OpaquePointer
    let input, output: SyntheticBlock

    init(inputPlanar: Bool, outputPlanar: Bool) throws {
        processor = try XCTUnwrap(MBProcessorCreate(48_000))
        context = try XCTUnwrap(MBRenderCreate(processor, inputPlanar, outputPlanar))
        input = SyntheticBlock(planar: inputPlanar, source: true)
        output = SyntheticBlock(planar: outputPlanar, source: false)
    }

    func render() {
        withUnsafePointer(to: AudioTimeStamp()) { time in
            let result = MBRenderIO(1, time, input.list.unsafePointer, time, output.list.unsafeMutablePointer,
                                    time, UnsafeMutableRawPointer(context))
            XCTAssertEqual(result, noErr)
        }
    }

    deinit {
        MBRenderDestroy(context)
        MBProcessorDestroy(processor)
    }
}
