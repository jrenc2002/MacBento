/**
 * [INPUT]: 控制器指定输出设备和参数。Core Audio 提供单流 tap，AudioDSP 负责无锁渲染。
 * [OUTPUT]: SoftwareAudioSession 按 UID 固定输出，支持更新参数、计量、停止和主线程故障通知。
 * [POS]: Audio 的软件音效传输层。只在私有聚合设备内回放，不切换系统默认输出。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AudioDSP
import CoreAudio
import Foundation

private struct SessionError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }

    static func check(_ status: OSStatus, _ action: String) throws {
        guard status == noErr else { throw Self("\(action)（Core Audio \(status)）。") }
    }
}

// MARK: - 只接受原生字节序的双声道浮点数。平面和交错缓冲可以独立组合。
struct StereoFormat: Equatable {
    let rate: Double
    let planar: Bool

    init(_ format: AudioStreamBasicDescription) throws {
        rate = format.mSampleRate
        let flags = format.mFormatFlags
        planar = flags & kAudioFormatFlagIsNonInterleaved != 0
        guard rate.isFinite, rate > 0, format.mFormatID == kAudioFormatLinearPCM,
              flags & ~kAudioFormatFlagIsNonInterleaved == kAudioFormatFlagsNativeFloatPacked,
              format.mChannelsPerFrame == 2, format.mBitsPerChannel == 32,
              format.mFramesPerPacket == 1, format.mBytesPerFrame == (planar ? 4 : 8),
              format.mBytesPerPacket == format.mBytesPerFrame else {
            throw SessionError("软件音效需要 Float32 双声道 PCM 音频流。")
        }
    }
}

struct AudioSessionPlan {
    let uid: String
    let tapUID: String
    let aggregateUID = SoftwareAudioSession.aggregateUIDPrefix + UUID().uuidString

    var composition: [String: Any] {
        [
            kAudioAggregateDeviceUIDKey: aggregateUID,
            kAudioAggregateDeviceNameKey: "MacBento 音效",
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceMainSubDeviceKey: uid,
            kAudioAggregateDeviceSubDeviceListKey: [[
                kAudioSubDeviceUIDKey: uid,
                kAudioSubDeviceInputChannelsKey: 0,
                kAudioSubDeviceOutputChannelsKey: 2
            ]],
            // 不等待应用开始播放。目标输出提供时钟，tap 补偿时钟漂移。
            kAudioAggregateDeviceTapAutoStartKey: false,
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapUIDKey: tapUID,
                kAudioSubTapDriftCompensationKey: true
            ]]
        ]
    }

    static func target(inputs: [AudioObjectID], outputs: [AudioObjectID],
                       stereo: [UInt32]) throws -> AudioObjectID {
        guard inputs.isEmpty else {
            throw SessionError("这台输出设备包含输入流。为避免接入麦克风，请选择独立的输出设备。")
        }
        guard outputs.count == 1, outputs[0] != kAudioObjectUnknown, stereo == [1, 2] else {
            throw SessionError("需要一条立体声输出流，左右声道依次为 1 和 2。")
        }
        return outputs[0]
    }

    func verify(deviceUIDs: [String], clock: String?, taps: [String],
                inputs: [AudioObjectID], outputs: [AudioObjectID]) throws {
        guard deviceUIDs == [uid], clock == uid, taps == [tapUID],
              inputs.count == 1, outputs.count == 1, inputs[0] != outputs[0],
              inputs[0] != kAudioObjectUnknown, outputs[0] != kAudioObjectUnknown else {
            throw SessionError("无法核实音效设备的输出、时钟或唯一输入。")
        }
    }
}

// MARK: - 复用设备属性地址。读取数组前核对总长度，防止把多条流截断成一条。
private extension AudioProperty {
    static func global(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> Self {
        Self(id, selector, scope: kAudioObjectPropertyScopeGlobal)
    }

    func read<T>(_ value: inout T) -> Bool {
        var key = address
        let length = UInt32(MemoryLayout<T>.size)
        var size = length
        return withUnsafeMutableBytes(of: &value) { buffer in
            AudioObjectGetPropertyData(object, &key, 0, nil, &size, buffer.baseAddress!) == noErr && size == length
        }
    }

    var string: String? {
        var value: Unmanaged<CFString>?
        guard read(&value) else { return nil }
        return value?.takeRetainedValue() as String?
    }

    var strings: [String] {
        var value: Unmanaged<CFArray>?
        guard read(&value) else { return [] }
        return value?.takeRetainedValue() as? [String] ?? []
    }

    func words() throws -> [UInt32] {
        var key = address
        var size: UInt32 = 0
        let error = SessionError("无法核实设备的音频流或声道顺序。")
        guard AudioObjectGetPropertyDataSize(object, &key, 0, nil, &size) == noErr,
              Int(size).isMultiple(of: MemoryLayout<UInt32>.stride) else { throw error }
        if size == 0 { return [] }
        var data = [UInt32](repeating: 0, count: Int(size) / MemoryLayout<UInt32>.stride)
        let status = data.withUnsafeMutableBytes {
            AudioObjectGetPropertyData(object, &key, 0, nil, &size, $0.baseAddress!)
        }
        guard status == noErr, Int(size) == data.count * MemoryLayout<UInt32>.stride else { throw error }
        return data
    }

    func format() throws -> StereoFormat {
        var value = AudioStreamBasicDescription()
        guard read(&value) else { throw SessionError("无法读取当前音频格式。") }
        return try StereoFormat(value)
    }
}

// MARK: - 监听变化后重新读取同一条路径。重复通知不应中断播放。
private struct StereoPath: Equatable {
    let hardware, input, output: AudioObjectID
    let source, destination: StereoFormat

    static func hardware(_ device: AudioDeviceID, uid: String) throws -> AudioObjectID {
        guard SoftwareAudioSession.uid(of: device) == uid,
              AudioProperty.global(device, kAudioDevicePropertyDeviceIsAlive).word == 1 else {
            throw SessionError("输出设备已断开或身份已变化。")
        }
        let stream = try AudioSessionPlan.target(
            inputs: AudioProperty(device, kAudioDevicePropertyStreams, scope: kAudioDevicePropertyScopeInput).words(),
            outputs: AudioProperty(device, kAudioDevicePropertyStreams).words(),
            stereo: AudioProperty(device, kAudioDevicePropertyPreferredChannelsForStereo).words()
        )
        _ = try format(stream, input: false)
        return stream
    }

    private static func format(_ stream: AudioObjectID, input: Bool) throws -> StereoFormat {
        guard AudioProperty.global(stream, kAudioStreamPropertyDirection).word == (input ? 1 : 0),
              AudioProperty.global(stream, kAudioStreamPropertyStartingChannel).word == 1 else {
            throw SessionError("无法核实音频流方向或起始声道。")
        }
        return try AudioProperty.global(stream, kAudioStreamPropertyVirtualFormat).format()
    }

    init(device: AudioDeviceID, aggregate: AudioDeviceID, tap: AudioObjectID, plan: AudioSessionPlan) throws {
        hardware = try Self.hardware(device, uid: plan.uid)
        guard SoftwareAudioSession.uid(of: aggregate) == plan.aggregateUID,
              AudioProperty.global(aggregate, kAudioDevicePropertyDeviceIsAlive).word == 1,
              AudioProperty.global(tap, kAudioTapPropertyUID).string == plan.tapUID else {
            throw SessionError("音效设备或音频通道已失效。")
        }
        let inputs = try AudioProperty(aggregate, kAudioDevicePropertyStreams,
                                       scope: kAudioDevicePropertyScopeInput).words()
        let outputs = try AudioProperty(aggregate, kAudioDevicePropertyStreams).words()
        try plan.verify(
            deviceUIDs: AudioProperty.global(aggregate, kAudioAggregateDevicePropertyFullSubDeviceList).strings,
            clock: AudioProperty.global(aggregate, kAudioAggregateDevicePropertyMainSubDevice).string,
            taps: AudioProperty.global(aggregate, kAudioAggregateDevicePropertyTapList).strings,
            inputs: inputs, outputs: outputs
        )
        input = inputs[0]
        output = outputs[0]
        source = try Self.format(input, input: true)
        destination = try Self.format(output, input: false)
        let tapFormat = try AudioProperty.global(tap, kAudioTapPropertyFormat).format()
        let physical = try Self.format(hardware, input: false)
        var physicalRate = 0.0, aggregateRate = 0.0
        guard AudioProperty.global(device, kAudioDevicePropertyNominalSampleRate).read(&physicalRate),
              AudioProperty.global(aggregate, kAudioDevicePropertyNominalSampleRate).read(&aggregateRate),
              source == tapFormat, destination == physical, source.rate == destination.rate,
              source.rate == physicalRate, source.rate == aggregateRate else {
            throw SessionError("输出设备与音效通道的采样率或缓冲布局不一致。")
        }
    }

    func properties(device: AudioDeviceID, aggregate: AudioDeviceID, tap: AudioObjectID) -> [AudioProperty] {
        var keys: [AudioProperty] = [
            .global(tap, kAudioTapPropertyFormat),
            .global(aggregate, kAudioAggregateDevicePropertyComposition),
            AudioProperty(device, kAudioDevicePropertyPreferredChannelsForStereo)
        ]
        for id in [device, aggregate] {
            keys.append(.global(id, kAudioDevicePropertyDeviceIsAlive))
            keys.append(.global(id, kAudioDevicePropertyNominalSampleRate))
            keys.append(AudioProperty(id, kAudioDevicePropertyStreams))
            keys.append(AudioProperty(id, kAudioDevicePropertyStreams, scope: kAudioDevicePropertyScopeInput))
        }
        for id in [hardware, input, output] { keys.append(.global(id, kAudioStreamPropertyVirtualFormat)) }
        return keys
    }
}

// MARK: - 按获得顺序持有资源。构造中途抛错与用户停用共用一条释放路径。
private final class SessionResources {
    var tap = AudioObjectID(kAudioObjectUnknown)
    var aggregate = AudioDeviceID(kAudioObjectUnknown)
    var processor: OpaquePointer?
    var render: OpaquePointer?
    var callback: AudioDeviceIOProcID?
    var observations: [AudioObservation] = []
    var timer: DispatchSourceTimer?

    deinit { close() }

    func close() {
        if let render { MBRenderDisable(render) }
        timer?.cancel()
        timer = nil
        observations.removeAll()
        var detached = true
        if let callback {
            let stopped = AudioDeviceStop(aggregate, callback)
            let removed = AudioDeviceDestroyIOProcID(aggregate, callback)
            detached = stopped == noErr || removed == noErr
            self.callback = nil
        }
        if aggregate != kAudioObjectUnknown {
            let destroyed = AudioHardwareDestroyAggregateDevice(aggregate)
            detached = detached || destroyed == noErr
            aggregate = kAudioObjectUnknown
        }
        if #available(macOS 14.2, *), tap != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tap)
            tap = kAudioObjectUnknown
        }
        // 三种停用操作都失败时，系统仍可能回调。保留回调借用的两块内存。
        if detached {
            if let render { MBRenderDestroy(render) }
            if let processor { MBProcessorDestroy(processor) }
        }
        render = nil
        processor = nil
    }

    @available(macOS 14.2, *)
    func prepare(device: AudioDeviceID, uid: String, parameters: MBParameters) throws -> (AudioSessionPlan, StereoPath) {
        _ = try StereoPath.hardware(device, uid: uid)
        let process = try Self.processObject()
        let description = CATapDescription(excludingProcesses: [process], deviceUID: uid, stream: 0)
        description.name = "MacBento 音效"
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped
        guard description.isPrivate, description.muteBehavior == .mutedWhenTapped,
              description.isExclusive, !description.isMixdown, description.processes == [process],
              description.deviceUID == uid, description.stream == 0 else {
            throw SessionError("无法隔离本应用的回放音频。")
        }
        try SessionError.check(AudioHardwareCreateProcessTap(description, &tap),
                               "无法接入系统音频，请检查“隐私与安全性”中的系统音频录制权限")
        guard tap != kAudioObjectUnknown,
              let tapUID = AudioProperty.global(tap, kAudioTapPropertyUID).string, !tapUID.isEmpty else {
            throw SessionError("无法识别系统提供的音频通道。")
        }
        let plan = AudioSessionPlan(uid: uid, tapUID: tapUID)
        try SessionError.check(AudioHardwareCreateAggregateDevice(plan.composition as CFDictionary, &aggregate),
                               "无法创建私有音效设备")
        guard aggregate != kAudioObjectUnknown else { throw SessionError("音效设备未就绪。") }
        let route = try StereoPath(device: device, aggregate: aggregate, tap: tap, plan: plan)
        processor = MBProcessorCreate(route.source.rate)
        guard let processor else { throw SessionError("无法按当前采样率初始化音效。") }
        var initial = parameters
        MBProcessorUpdate(processor, &initial)
        render = MBRenderCreate(processor, route.source.planar, route.destination.planar)
        guard let render else { throw SessionError("无法建立音效缓冲。") }
        try SessionError.check(MBRenderRegister(aggregate, render, &callback), "无法连接音效回调")
        return (plan, route)
    }

    private static func processObject() throws -> AudioObjectID {
        let property = AudioProperty.system(kAudioHardwarePropertyTranslatePIDToProcessObject)
        var address = property.address
        var pid = getpid()
        var object = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout.size(ofValue: object))
        let status = AudioObjectGetPropertyData(property.object, &address, UInt32(MemoryLayout<pid_t>.size),
                                                &pid, &size, &object)
        guard status == noErr, object != kAudioObjectUnknown, size == MemoryLayout<AudioObjectID>.size,
              AudioProperty.global(object, kAudioProcessPropertyPID).word == UInt32(pid) else {
            throw SessionError("无法核实本应用的音频进程，已取消接入以避免回声。")
        }
        return object
    }
}

@MainActor
final class SoftwareAudioSession {
    nonisolated static let aggregateUIDPrefix = "io.github.jrenc2002.MacBento.audio."
    private let onFailure: @MainActor (String) -> Void
    private var resources: SessionResources?

    nonisolated static func uid(of id: AudioDeviceID) -> String? {
        guard id != kAudioObjectUnknown, let uid = AudioProperty.global(id, kAudioDevicePropertyDeviceUID).string,
              !uid.isEmpty else { return nil }
        return uid
    }

    init(device: AudioDeviceID, uid: String, parameters: MBParameters,
         onFailure: @escaping @MainActor (String) -> Void) throws {
        self.onFailure = onFailure
        guard #available(macOS 14.2, *) else { throw SessionError("软件音效需要 macOS 14.2 或更高版本。") }
        guard !uid.isEmpty, !uid.hasPrefix(Self.aggregateUIDPrefix), device != kAudioObjectUnknown else {
            throw SessionError("请选择有效的外部或内建音频输出。")
        }
        guard let purpose = Bundle.main.object(forInfoDictionaryKey: "NSAudioCaptureUsageDescription") as? String,
              !purpose.isEmpty else { throw SessionError("请从完整的 MacBento 应用中启用软件音效。") }

        let path = SessionResources()
        resources = path
        do {
            let (plan, route) = try path.prepare(device: device, uid: uid, parameters: parameters)
            try watch(path, device: device, plan: plan, route: route)
            guard let callback = path.callback,
                  try StereoPath(device: device, aggregate: path.aggregate, tap: path.tap, plan: plan) == route else {
                throw SessionError("启动期间音频路径发生变化，请重新启用。")
            }
            try SessionError.check(AudioDeviceStart(path.aggregate, callback),
                                   "无法启动音效，请检查系统音频录制权限与输出设备")
        } catch {
            stop()
            throw error
        }
    }

    func update(_ parameters: MBParameters) {
        guard let processor = resources?.processor else { return }
        var value = parameters
        MBProcessorUpdate(processor, &value)
    }

    func meters() -> MBMeters {
        guard let processor = resources?.processor else { return MBMeters() }
        return MBProcessorMeters(processor)
    }

    func clearClip() {
        if let processor = resources?.processor { MBProcessorClearClip(processor) }
    }

    func stop() {
        let path = resources
        resources = nil
        path?.close()
    }

    private func fail(_ message: String) {
        guard resources != nil else { return }
        stop()
        onFailure(message)
    }

    private func watch(_ path: SessionResources, device: AudioDeviceID,
                       plan: AudioSessionPlan, route: StereoPath) throws {
        let keys = route.properties(device: device, aggregate: path.aggregate, tap: path.tap)
        for property in keys + [.system(kAudioHardwarePropertyServiceRestarted)] {
            guard let token = AudioObservation(property, onChange: { [weak self] in
                guard let self, let current = self.resources else { return }
                if property.address.mSelector == kAudioHardwarePropertyServiceRestarted {
                    self.fail("系统音频服务已重启，请重新启用音效。")
                    return
                }
                do {
                    let new = try StereoPath(device: device, aggregate: current.aggregate, tap: current.tap, plan: plan)
                    if new != route { self.fail("音频通道或采样率已变化，请重新启用音效。") }
                } catch { self.fail(error.localizedDescription) }
            }) else { throw SessionError("无法监听设备变化，已取消音效接入。") }
            path.observations.append(token)
        }
        // 仅检查回调锁存的格式错误。等待授权或没有应用播放声音时可以长期无帧。
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + .seconds(1), repeating: .seconds(1), leeway: .milliseconds(100))
        timer.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let render = self?.resources?.render, MBRenderFailed(render) else { return }
                self?.fail("声音缓冲大小或声道布局发生变化，已停止音效。")
            }
        }
        path.timer = timer
        timer.resume()
    }
}
