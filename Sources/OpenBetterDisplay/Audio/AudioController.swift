/**
 * [INPUT]: 依赖 CoreAudioOutput 提供系统输出变更、声道属性与可写性
 * [OUTPUT]: 提供 AudioController.shared，供音量快捷键、菜单与声音面板共用
 * [POS]: 绑定当前默认输出，切换设备时丢弃旧监听，写入前再次核对目标
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AudioToolbox
import Combine
import Foundation

struct AudioLevel {
    static func decode(_ bits: UInt32) -> Double? {
        let value = Double(Float(bitPattern: bits))
        return (0...1).contains(value) ? value : nil
    }

    static func encode(_ value: Double) -> UInt32? {
        guard value.isFinite else { return nil }
        return Float(max(0, min(1, value))).bitPattern
    }
}

private struct AudioControls {
    let volumeKey: AudioProperty
    let muteKey: AudioProperty
    let balanceKey: AudioProperty

    let volume: Double?
    let muted: Bool?
    let balance: Double?
    let canSetVolume: Bool
    let canMute: Bool
    let canBalance: Bool

    init(device: AudioDeviceID) {
        let master = AudioProperty(device, kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        let scalar = AudioProperty(device, kAudioDevicePropertyVolumeScalar)
        // 优先使用系统主音量。它会保留各声道原有的相对增益。
        if let value = master.word.flatMap(AudioLevel.decode) {
            volumeKey = master
            volume = value
        } else {
            volumeKey = scalar
            volume = scalar.word.flatMap(AudioLevel.decode)
        }
        muteKey = AudioProperty(device, kAudioDevicePropertyMute)
        balanceKey = AudioProperty(device, kAudioHardwareServiceDeviceProperty_VirtualMainBalance)
        muted = muteKey.word.map { $0 != 0 }
        balance = balanceKey.word.flatMap(AudioLevel.decode)
        canSetVolume = volume != nil && volumeKey.isWritable
        canMute = muted != nil && muteKey.isWritable
        canBalance = balance != nil && balanceKey.isWritable
    }
}

@MainActor
final class AudioController: ObservableObject {
    static let shared = AudioController()

    @Published private(set) var outputs: [AudioOutput] = []
    @Published private(set) var outputID = AudioDeviceID(kAudioObjectUnknown)
    @Published private(set) var errorMessage: String?
    @Published private var controls: AudioControls?

    private let defaultOutput = AudioProperty.system(kAudioHardwarePropertyDefaultOutputDevice)
    private var systemObservers: [AudioObservation] = []
    private var deviceObservers: [AudioObservation] = []

    var outputName: String { outputs.first { $0.id == outputID }?.name ?? "未识别音频输出" }
    var volume: Double? { controls?.volume }
    var muted: Bool? { controls?.muted }
    var balance: Double? { controls?.balance }
    var canSetVolume: Bool { controls?.canSetVolume == true }
    var canMute: Bool { controls?.canMute == true }
    var canBalance: Bool { controls?.canBalance == true }

    private init() {
        systemObservers = [defaultOutput, .system(kAudioHardwarePropertyDevices)].compactMap { property in
            AudioObservation(property) { [weak self] in self?.refresh() }
        }
        refresh()
    }

    func refresh() {
        let next = defaultOutput.word ?? kAudioObjectUnknown
        outputs = AudioOutput.discover(current: next)
        if next != outputID {
            deviceObservers.removeAll()
            errorMessage = nil
            outputID = next
        }
        guard next != kAudioObjectUnknown else {
            controls = nil
            return
        }
        if deviceObservers.isEmpty {
            // 部分驱动只通知各声道变化。通配声道让键盘和系统设置的调整也能刷新界面。
            let keys: [AudioObjectPropertySelector] = [
                kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyMute,
                kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                kAudioHardwareServiceDeviceProperty_VirtualMainBalance
            ]
            deviceObservers = keys.compactMap { key in
                let property = AudioProperty(next, key, element: kAudioObjectPropertyElementWildcard)
                return AudioObservation(property) { [weak self] in
                    guard let self, self.outputID == next else { return }
                    self.controls = AudioControls(device: next)
                }
            }
        }
        controls = AudioControls(device: next)
    }

    func selectOutput(_ id: AudioDeviceID) {
        guard id != outputID, outputs.contains(where: { $0.id == id && $0.selectable }) else { return }
        let result = defaultOutput.write(id)
        refresh()
        errorMessage = result == noErr ? nil : "无法切换音频输出（\(result)）。"
    }

    func setVolume(_ value: Double) {
        guard let controls, controls.canSetVolume, let word = AudioLevel.encode(value) else { return }
        write(word, to: controls.volumeKey)
    }

    func adjustVolume(by delta: Double) {
        guard let volume else { return }
        setVolume(volume + delta)
    }

    func toggleMute() {
        guard let controls, controls.canMute, let muted else { return }
        write(muted ? 0 : 1, to: controls.muteKey)
    }

    func setBalance(_ value: Double) {
        guard let controls, controls.canBalance, let word = AudioLevel.encode(value) else { return }
        write(word, to: controls.balanceKey)
    }

    private func write(_ word: UInt32, to property: AudioProperty) {
        guard defaultOutput.word == property.object else {
            refresh()
            errorMessage = "音频输出已切换，请重新调整。"
            return
        }
        let result = property.write(word)
        controls = AudioControls(device: outputID)
        errorMessage = result == noErr ? nil : "设备拒绝了声音调整（\(result)）。"
    }
}
