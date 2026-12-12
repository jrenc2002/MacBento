/**
 * [INPUT]: ColorSync 提供已安装的配置和设备默认配置标识。
 * [OUTPUT]: DisplayProfile 提供已安装 RGB 配置和当前文件地址，ProfileSelection 区分出厂配置和自定义文件。一次读取同时提供选择和文件地址。
 * [POS]: Color 的持久配置边界。按 UUID 撤回试用，避免重插后覆盖另一屏的配置。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import ColorSync
import CoreGraphics
import Foundation

struct DisplayProfile: Identifiable, Sendable {
    let id: URL
    let name: String

    static func currentURL(_ id: CGDirectDisplayID) -> URL? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        if let url = ProfileSelection.details(uuid: uuid)?.url { return url }
        guard let profile = ColorSyncProfileCreateWithDisplayID(id)?.takeRetainedValue(),
              let url = ColorSyncProfileGetURL(profile, nil)?.takeUnretainedValue() as URL?,
              url.isFileURL else { return nil }
        return url
    }

    static func installed() -> [DisplayProfile] {
        var profiles: [URL: String] = [:]
        let options = [kColorSyncWaitForCacheReply.takeUnretainedValue() as String: true]
        let collect: ColorSyncProfileIterateCallback = { item, context in
            guard let item = item as? [String: Any], let context,
                  item[kColorSyncProfileClass.takeUnretainedValue() as String] as? String
                    == kColorSyncSigDisplayClass.takeUnretainedValue() as String,
                  item[kColorSyncProfileColorSpace.takeUnretainedValue() as String] as? String
                    == kColorSyncSigRgbData.takeUnretainedValue() as String,
                  let url = item[kColorSyncProfileURL.takeUnretainedValue() as String] as? URL,
                  url.isFileURL else { return true }
            let name = item[kColorSyncProfileDescription.takeUnretainedValue() as String] as? String
            context.assumingMemoryBound(to: [URL: String].self).pointee[url] = name ?? url.lastPathComponent
            return true
        }
        withUnsafeMutablePointer(to: &profiles) { context in
            ColorSyncIterateInstalledProfilesWithOptions(collect, nil, context, options as CFDictionary, nil)
        }
        return profiles.map { DisplayProfile(id: $0.key, name: $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

enum ProfileSelection: Hashable {
    case factory
    case custom(URL)

    var isReadable: Bool {
        guard case .custom(let url) = self else { return true }
        guard url.isFileURL,
              let values = try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey, .isReadableKey])
        else { return false }
        return values.isRegularFile == true && values.isReadable == true
    }

    // ColorSync 返回解析过符号链接的路径。Picker 的哈希仍按原 URL 计算。
    func matches(_ other: Self) -> Bool {
        guard case .custom(let left) = self, case .custom(let right) = other else { return self == other }
        return left.resolvingSymlinksInPath().path == right.resolvingSymlinksInPath().path
    }

    static func read(_ id: CGDirectDisplayID) -> Self? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return read(uuid: uuid)
    }

    static func read(uuid: CFUUID) -> Self? {
        details(uuid: uuid)?.selection
    }

    static func details(uuid: CFUUID) -> (selection: Self, url: URL?)? {
        let deviceClass = kColorSyncDisplayDeviceClass.takeUnretainedValue()
        guard let info = ColorSyncDeviceCopyDeviceInfo(deviceClass, uuid)?.takeRetainedValue() as? [String: Any]
        else { return nil }
        let factoryKey = kColorSyncFactoryProfiles.takeUnretainedValue() as String
        let customKey = kColorSyncCustomProfiles.takeUnretainedValue() as String
        let defaultKey = kColorSyncDeviceDefaultProfileID.takeUnretainedValue() as String
        guard let factory = info[factoryKey] as? [String: Any] else { return nil }
        let custom = info[customKey] as? [String: Any] ?? [:]
        guard let selection = selection(factory: factory, custom: custom, defaultKey: defaultKey) else { return nil }
        if case let .custom(url) = selection { return (selection, url) }
        let key = defaultID(factory, defaultKey: defaultKey)
        let record = key.flatMap { factory[$0] as? [String: Any] }
        return (selection, record?[kColorSyncDeviceProfileURL.takeUnretainedValue() as String] as? URL)
    }

    private static func defaultID(_ factory: [String: Any], defaultKey: String) -> String? {
        factory[defaultKey] as? String ?? (factory.count == 1 ? factory.keys.first : nil)
    }

    static func selection(factory: [String: Any], custom: [String: Any], defaultKey: String) -> Self? {
        guard let id = defaultID(factory, defaultKey: defaultKey) else { return nil }
        guard let value = custom[id] ?? custom[defaultKey], !(value is NSNull) else { return .factory }
        guard let url = value as? URL else { return nil }
        return .custom(url)
    }

    func write(_ id: CGDirectDisplayID) -> Bool {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return false }
        return write(uuid: uuid)
    }

    func write(uuid: CFUUID) -> Bool {
        let value: Any
        switch self {
        case .factory: value = NSNull()
        case .custom(let url):
            guard isReadable else { return false }
            value = url
        }
        let key = kColorSyncDeviceDefaultProfileID.takeUnretainedValue() as String
        return ColorSyncDeviceSetCustomProfiles(
            kColorSyncDisplayDeviceClass.takeUnretainedValue(), uuid, [key: value] as CFDictionary
        )
    }
}
