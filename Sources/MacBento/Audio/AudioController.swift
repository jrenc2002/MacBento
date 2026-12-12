/**
 * [INPUT]: CoreAudioOutput 提供系统属性。SoftwareAudioRack 按设备保存用户选择的音效。
 * [OUTPUT]: AudioController.shared 为快捷键、菜单与声音面板共享设备清单和当前读数。
 * [POS]: 主音量跟随默认输出。软件会话留在原设备，身份变化时停止。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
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

    @Published private(set) var currentRack: SoftwareAudioRack?
    private var racks = [String: SoftwareAudioRack]()
    private var observers = Set<AnyCancellable>()
    private var rackUpdates: AnyCancellable?

    private let defaultOutput = AudioProperty.system(kAudioHardwarePropertyDefaultOutputDevice)
    private var systemObservers: [AudioObservation] = []
    private var deviceObservers: [AudioObservation] = []

    var outputName: String { outputs.first { $0.id == outputID }?.name ?? "未识别音频输出" }
    var nativeVolume: Double? { controls?.volume }
    var nativeMuted: Bool? { controls?.muted }
    var nativeWritable: Bool { controls?.canSetVolume == true }
    var balance: Double? { controls?.balance }
    var canBalance: Bool { controls?.canBalance == true }
    var canSetVolume: Bool { route.volumeAvailable }
    var canMute: Bool { route.muteAvailable }
    var route: AudioRoute {
        let mute = controls?.canMute == true
        return currentRack?.route(hardwareMute: mute) ?? AudioRouting().resolve(
            requested: false, running: false, hardwareVolume: nativeWritable, hardwareMute: mute)
    }

    var volume: Double? {
        switch route.volume {
        case .hardware: nativeVolume
        case .software: canSetVolume ? currentRack?.profile.level : nil
        case .combined: canSetVolume ? currentRack?.combinedPosition : nil
        }
    }

    var muted: Bool? {
        route.softwareMute ? (canMute ? currentRack?.profile.muted : nil) : nativeMuted
    }

    var warning: String? {
        if let message = currentRack?.failure ?? errorMessage { return message }
        if route.missingHardware { return "无法写入硬件音量。组合调节只改变软件音量。" }
        if route.volume == .combined && canSetVolume && volume == nil {
            return "两路音量已单独调节。移动组合滑块后重新同步。"
        }
        return nil
    }

    private init() {
        let center = NSWorkspace.shared.notificationCenter
        center.publisher(for: NSWorkspace.willSleepNotification).sink { [weak self] _ in
            self?.racks.values.forEach { $0.suspend() }
        }.store(in: &observers)
        center.publisher(for: NSWorkspace.didWakeNotification).sink { [weak self] _ in
            self?.refresh()
            self?.racks.values.forEach { $0.resume() }
        }.store(in: &observers)
        NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification).sink { [weak self] _ in
            self?.racks.values.forEach { $0.stop() }
        }.store(in: &observers)
        systemObservers = [defaultOutput, .system(kAudioHardwarePropertyDevices)].compactMap { property in
            AudioObservation(property) { [weak self] in self?.refresh() }
        }
        refresh()
    }

    // MARK: - 首次加载已经枚举设备。仅在系统通知不可用或默认输出改变时重新发现设备。
    func prepareForDisplay() {
        guard systemObservers.count == 2, outputID != kAudioObjectUnknown,
              outputs.contains(where: { $0.id == outputID }), defaultOutput.word == outputID else {
            refresh()
            return
        }
        readControls(outputID)
    }

    func refresh() {
        let next = defaultOutput.word ?? kAudioObjectUnknown
        outputs = AudioOutput.discover(current: next)
        updateRacks(current: next)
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
                    self.readControls(next)
                }
            }
        }
        readControls(next)
    }

    // MARK: - 音效只跟随唯一的设备标识。设备编号可在拔插后被复用。
    func rack(for device: AudioOutput) -> SoftwareAudioRack? {
        guard let uid = device.uid, outputs.filter({ $0.uid == uid }).count == 1,
              outputs.contains(device) else { return nil }
        if let rack = racks[uid] { return rack }
        let rack = SoftwareAudioRack(device: device.id, uid: uid, name: device.name)
        racks[uid] = rack
        return rack
    }

    private func updateRacks(current: AudioDeviceID) {
        racks = racks.filter { uid, rack in
            let matches = outputs.filter { $0.uid == uid }
            guard matches.count == 1, matches.first?.id == rack.device else {
                rack.stop()
                return false
            }
            return true
        }
        let next = outputs.first { $0.id == current }.flatMap { rack(for: $0) }
        guard next !== currentRack else { return }
        currentRack = next
        rackUpdates = next?.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
    }

    private func readControls(_ id: AudioDeviceID) {
        let snapshot = AudioControls(device: id)
        controls = snapshot
        currentRack?.syncHardware(level: snapshot.volume, writable: snapshot.canSetVolume)
    }

    func selectOutput(_ id: AudioDeviceID) {
        guard id != outputID, outputs.contains(where: { $0.id == id && $0.selectable }) else { return }
        let result = defaultOutput.write(id)
        refresh()
        errorMessage = result == noErr ? nil : "无法切换音频输出（\(result)）。"
    }

    func setVolume(_ value: Double) {
        guard value.isFinite, canSetVolume, verifyCurrent() else { return }
        let position = min(1, max(0, value))
        errorMessage = nil
        let rack = currentRack
        switch route.volume {
        case .hardware: setNativeVolume(position)
        case .software: rack?.profile.level = position
        case .combined:
            if let hardware = rack?.applyCombined(position) { setNativeVolume(hardware) }
        }
        if rack === currentRack, rack?.running == true,
           let desired = rack?.profile.routing.muteChange(at: position),
           let muted, muted != desired, canMute {
            setMuted(desired)
        }
    }

    func setNativeVolume(_ value: Double) {
        guard let controls, controls.canSetVolume, let word = AudioLevel.encode(value) else { return }
        write(word, to: controls.volumeKey)
    }

    func adjustVolume(by delta: Double) {
        guard let volume else {
            if route.volume == .combined { errorMessage = "请先用组合滑块同步音量。" }
            return
        }
        setVolume(volume + delta)
    }

    func toggleMute() {
        guard let muted else { return }
        setMuted(!muted)
    }

    private func setMuted(_ value: Bool) {
        guard canMute, verifyCurrent() else { return }
        if route.softwareMute { currentRack?.profile.muted = value }
        else if let controls { write(value ? 1 : 0, to: controls.muteKey) }
    }

    private func verifyCurrent() -> Bool {
        guard defaultOutput.word == outputID,
              currentRack == nil || SoftwareAudioSession.uid(of: outputID) == currentRack?.id else {
            refresh()
            errorMessage = "输出设备已变化，请重新调整。"
            return false
        }
        return true
    }

    func setBalance(_ value: Double) {
        guard let controls, controls.canBalance, let word = AudioLevel.encode(value) else { return }
        write(word, to: controls.balanceKey)
    }

    private func write(_ word: UInt32, to property: AudioProperty) {
        guard property.object == outputID, verifyCurrent() else {
            refresh()
            errorMessage = "音频输出已切换，请重新调整。"
            return
        }
        let result = property.write(word)
        readControls(outputID)
        errorMessage = result == noErr ? nil : "设备拒绝了声音调整（\(result)）。"
    }
}
