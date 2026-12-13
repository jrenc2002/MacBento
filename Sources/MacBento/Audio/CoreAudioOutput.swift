/**
 * [INPUT]: 依赖 CoreAudio 读取设备属性和通知，依赖 AudioToolbox 提供主音量与平衡选择器
 * [OUTPUT]: 向 AudioController 提供输出列表、属性读写和可释放的监听，向外屏音量键按需提供默认输出名称
 * [POS]: 设备属性读取边界。复用音效会话的 UID 查询，排除内部回放路径。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AudioToolbox
import CoreAudio
import Foundation

struct AudioOutput: Identifiable, Equatable {
    let id: AudioDeviceID
    let uid: String?
    let name: String
    let selectable: Bool

    static func defaultName() -> String? {
        let device = AudioProperty.system(kAudioHardwarePropertyDefaultOutputDevice)
        guard let id = device.word, id != kAudioObjectUnknown, let name = name(of: id),
              device.word == id else { return nil }
        return name
    }

    private static func name(of id: AudioDeviceID) -> String? {
        var property = AudioProperty(id, kAudioObjectPropertyName, scope: kAudioObjectPropertyScopeGlobal).address
        var name: Unmanaged<CFString>?
        var bytes = UInt32(MemoryLayout.size(ofValue: name))
        let result = AudioObjectGetPropertyData(id, &property, 0, nil, &bytes, &name)
        return result == noErr ? name?.takeRetainedValue() as String? : nil
    }

    static func discover(current: AudioDeviceID) -> [Self] {
        let devices = AudioProperty.system(kAudioHardwarePropertyDevices)
        var address = devices.address
        var size: UInt32 = 0
        let stride = MemoryLayout<AudioDeviceID>.stride
        guard AudioObjectGetPropertyDataSize(devices.object, &address, 0, nil, &size) == noErr,
              size > 0, Int(size).isMultiple(of: stride) else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / stride)
        let status = ids.withUnsafeMutableBytes { buffer in
            AudioObjectGetPropertyData(devices.object, &address, 0, nil, &size, buffer.baseAddress!)
        }
        guard status == noErr else { return [] }
        return ids.prefix(Int(size) / stride).compactMap { id -> Self? in
            let eligible = AudioProperty(id, kAudioDevicePropertyDeviceCanBeDefaultDevice).word == 1
            guard id != kAudioObjectUnknown, eligible || id == current else { return nil }
            let uid = SoftwareAudioSession.uid(of: id)
            guard uid?.hasPrefix(SoftwareAudioSession.aggregateUIDPrefix) != true else { return nil }
            let title = name(of: id)
            return Self(id: id, uid: uid, name: title ?? "输出设备 \(id)", selectable: eligible)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

struct AudioProperty {
    let object: AudioObjectID
    let address: AudioObjectPropertyAddress

    init(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector,
         scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput,
         element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) {
        object = id
        address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    static func system(_ selector: AudioObjectPropertySelector) -> Self {
        Self(AudioObjectID(kAudioObjectSystemObject), selector, scope: kAudioObjectPropertyScopeGlobal)
    }

    var isWritable: Bool {
        var key = address
        var flag = DarwinBoolean(false)
        return AudioObjectIsPropertySettable(object, &key, &flag) == noErr && flag.boolValue
    }

    // 属性均占四字节。音量和平衡按浮点位模式解码，静音和设备编号按无符号整数解码。
    var word: UInt32? {
        var key = address
        var result: UInt32 = 0
        var size = UInt32(MemoryLayout.size(ofValue: result))
        guard AudioObjectHasProperty(object, &key),
              AudioObjectGetPropertyData(object, &key, 0, nil, &size, &result) == noErr,
              size == MemoryLayout<UInt32>.size else { return nil }
        return result
    }

    func write(_ value: UInt32) -> OSStatus {
        var key = address
        var word = value
        let size = UInt32(MemoryLayout.size(ofValue: word))
        return AudioObjectSetPropertyData(object, &key, 0, nil, size, &word)
    }
}

final class AudioObservation {
    private let key: AudioProperty
    private let handler: AudioObjectPropertyListenerBlock

    init?(_ key: AudioProperty, onChange: @MainActor @escaping () -> Void) {
        self.key = key
        handler = { _, _ in Task { @MainActor in onChange() } }
        var address = key.address
        guard AudioObjectAddPropertyListenerBlock(key.object, &address, .main, handler) == noErr else {
            return nil
        }
    }

    deinit {
        var address = key.address
        AudioObjectRemovePropertyListenerBlock(key.object, &address, .main, handler)
    }
}
