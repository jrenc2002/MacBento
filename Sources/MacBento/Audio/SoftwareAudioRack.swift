/**
 * [INPUT]: AudioController 提供输出编号、稳定标识与硬件音量。AudioProfile 提供软件参数。
 * [OUTPUT]: SoftwareAudioRack 报告启动与结束。睡眠暂停时保留监听，故障时只保留用户选择。
 * [POS]: 每个输出拥有独立会话。切换默认输出不会把已授权的流改接到另一台设备。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AudioDSP
import Combine
import CoreAudio
import Foundation

@MainActor
protocol AudioProcessing: AnyObject {
    func update(_ parameters: MBParameters)
    func meters() -> MBMeters
    func clearClip()
    func stop()
}

extension SoftwareAudioSession: AudioProcessing {}

@MainActor
final class SoftwareAudioRack: ObservableObject, Identifiable {
    typealias Factory = @MainActor (AudioDeviceID, String, MBParameters, @escaping @MainActor (String) -> Void) throws -> AudioProcessing
    enum State: Equatable {
        case stopped, running, suspended, failed(String)

        var needsObservation: Bool { self == .running || self == .suspended }
    }

    nonisolated let id: String
    let device: AudioDeviceID
    let name: String
    private let defaults: UserDefaults
    private let factory: Factory
    private var session: AudioProcessing?
    private var generation = UUID()
    private var hardwareLevel: Double?
    private var hardwareWritable = false
    private var lastCombined: Double?
    var onActivityChanged: ((Bool) -> Void)?
    @Published private(set) var state = State.stopped {
        didSet {
            if oldValue.needsObservation != state.needsObservation {
                onActivityChanged?(state.needsObservation)
            }
        }
    }
    @Published var profile: AudioProfile {
        didSet {
            guard profile != oldValue else { return }
            if profile.mapping != oldValue.mapping || profile.level != oldValue.level { lastCombined = nil }
            profile.save(id, to: defaults)
            session?.update(parameters)
        }
    }

    init(device: AudioDeviceID, uid: String, name: String,
         defaults: UserDefaults = .standard, factory: @escaping Factory = { device, uid, parameters, failure in
             try SoftwareAudioSession(device: device, uid: uid, parameters: parameters, onFailure: failure)
         }) {
        self.device = device
        self.id = uid
        self.name = name
        self.defaults = defaults
        self.factory = factory
        profile = AudioProfile.load(uid, from: defaults)
    }

    var requested: Bool { state != .stopped }
    var running: Bool { state == .running }
    var failure: String? {
        if case .failed(let reason) = state { return reason }
        return nil
    }

    func route(hardwareMute: Bool) -> AudioRoute {
        profile.routing.resolve(requested: requested, running: running, hardwareVolume: hardwareWritable,
                                hardwareMute: hardwareMute)
    }

    // MARK: - 硬件通知不能改写软件衰减。两路分开操作后只报告能够反算的位置。
    var combinedPosition: Double? {
        guard hardwareWritable, let hardwareLevel else { return lastCombined }
        return profile.mapping.position(hardware: hardwareLevel, software: profile.level)
    }

    private var parameters: MBParameters {
        let logical: Double?
        switch route(hardwareMute: false).volume {
        case .hardware: logical = hardwareLevel
        case .software: logical = profile.level
        case .combined: logical = combinedPosition
        }
        return profile.parameters(logicalVolume: logical)
    }

    func syncHardware(level: Double?, writable: Bool) {
        guard level != hardwareLevel || writable != hardwareWritable else { return }
        hardwareLevel = level
        hardwareWritable = writable
        if profile.tuning.loudness { session?.update(parameters) }
    }

    func applyCombined(_ value: Double) -> Double? {
        guard running, profile.routing.combines, profile.routing.provideVolume,
              value.isFinite else { return nil }
        let position = min(1, max(0, value))
        let pair = profile.mapping.levels(at: position)
        if profile.level != pair.software { profile.level = pair.software }
        lastCombined = position
        if !hardwareWritable && profile.tuning.loudness { session?.update(parameters) }
        guard hardwareWritable else { return nil }
        if let hardwareLevel, abs(hardwareLevel - pair.hardware) < 0.00001 { return nil }
        return pair.hardware
    }

    // MARK: - 一次启动只拥有一次回调。旧会话的延迟通知不能中断后续启动。
    func start() {
        guard !running else { return }
        let token = UUID()
        generation = token
        state = .running
        // 首次申请监听会重查设备。若此时已断开，控制器会撤销本次启动。
        guard generation == token else { return }
        do {
            let playback = try factory(device, id, parameters) { [weak self] reason in
                guard let self, self.generation == token else { return }
                self.end(.failed(reason))
            }
            guard generation == token else {
                playback.stop()
                return
            }
            session = playback
        } catch {
            if generation == token { end(.failed(error.localizedDescription)) }
        }
    }

    private func end(_ next: State) {
        generation = UUID()
        session?.stop()
        session = nil
        state = next
    }

    func stop() { end(.stopped) }
    func suspend() { if running { end(.suspended) } }
    func resume() { if state == .suspended { start() } }
    func meters() -> MBMeters? { session?.meters() }
    func clearClip() { session?.clearClip() }
}
