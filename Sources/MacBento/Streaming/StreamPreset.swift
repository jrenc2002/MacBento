/**
 * [INPUT]: 从 StreamImage 提取几何与视频滤镜。另一类记录 StreamSetup 在画面之外加上整屏身份。
 * [OUTPUT]: StreamPreset 可跨窗口套用。StreamRecordStore 为两类记录分开保存带版本的集合。
 * [POS]: 旧画面预设没有来源。两类记录共用参数校验与冲突检测，替换和删除须复核原记录。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

protocol StreamRecord: Codable, Equatable, Identifiable where ID == String {
    static var storageKey: String { get }
    var name: String { get }
    func validate() throws
}

struct StreamPreset: StreamRecord {
    static let storageKey = "stream.picturePresets"
    static let maxNameLength = 40
    let name: String
    let crop: StreamCrop?
    let scale: StreamImage.Scale
    let zoom: CGFloat
    let anchor: StreamAnchor
    let rotation: Int
    let flipX: Bool
    let flipY: Bool
    let filters: StreamVideoFilters

    var id: String { name.lowercased() }

    init(name: String, style: StreamImage) throws {
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        crop = style.crop
        scale = style.scale
        zoom = style.zoom
        anchor = style.anchor
        rotation = style.rotation
        flipX = style.flipX
        flipY = style.flipY
        filters = style.filters
        try validate()
    }

    func validate() throws {
        guard !name.isEmpty, name.count <= Self.maxNameLength,
              name == name.trimmingCharacters(in: .whitespacesAndNewlines),
              name.rangeOfCharacter(from: .newlines) == nil,
              !name.utf8.contains(where: { $0 < 32 }) else { throw StreamPresetError.invalidName }
        guard StreamImage.zoomRange.contains(zoom), StreamImage.rotations.contains(rotation),
              crop?.isValid != false, filters.hasValidValues else { throw StreamPresetError.invalidParameters }
    }

    func applying(to current: StreamImage) throws -> StreamImage {
        try validate()
        var next = current
        next.crop = crop
        next.scale = scale
        next.zoom = zoom
        next.anchor = anchor
        next.rotation = rotation
        next.flipX = flipX
        next.flipY = flipY
        next.filters = filters
        return next
    }
}

enum StreamPresetError: LocalizedError, Equatable {
    case invalidName, invalidParameters, duplicate, full, unsupportedVersion, unreadable, changed, inactive

    var errorDescription: String? {
        switch self {
        case .invalidName: "请填写 1 至 \(StreamPreset.maxNameLength) 字的单行名称。"
        case .invalidParameters: "选区、缩放、旋转或滤镜参数超出范围。"
        case .duplicate: "已有同名预设。请确认替换或改用其他名称。"
        case .full: "最多保存 \(StreamPresetStore.capacity) 条预设。请先删除一条或替换同名预设。"
        case .unsupportedVersion: "无法识别已存预设的版本。原始数据已保留。"
        case .unreadable: "已存预设格式错误或参数越界。原始数据已保留。"
        case .changed: "已存预设发生变化。请重新选择。"
        case .inactive: "该播放窗口已关闭或切换。请重新选择。"
        }
    }
}

typealias StreamPresetStore = StreamRecordStore<StreamPreset>

struct StreamRecordStore<Record: StreamRecord> {
    static var key: String { Record.storageKey }
    static var capacity: Int { 32 }
    private static var version: Int { 1 }
    private static var maxBytes: Int { 256 * 1024 }
    private let defaults: UserDefaults

    private struct Header: Decodable {
        let version: Int
    }

    private struct Archive: Codable {
        let version: Int
        let presets: [Record]
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func read() throws -> [Record] {
        guard let stored = defaults.object(forKey: Self.key) else { return [] }
        let decoder = JSONDecoder()
        guard let data = stored as? Data, data.count <= Self.maxBytes,
              let header = try? decoder.decode(Header.self, from: data) else { throw StreamPresetError.unreadable }
        guard header.version == Self.version else { throw StreamPresetError.unsupportedVersion }
        guard let archive = try? decoder.decode(Archive.self, from: data),
              archive.presets.count <= Self.capacity,
              Set(archive.presets.map(\.id)).count == archive.presets.count else { throw StreamPresetError.unreadable }
        do {
            for preset in archive.presets { try preset.validate() }
        } catch { throw StreamPresetError.unreadable }
        return archive.presets
    }

    func save(_ preset: Record, replacing confirmed: Record? = nil) throws -> [Record] {
        try preset.validate()
        var presets = try read()
        if let confirmed {
            guard confirmed.id == preset.id, let index = presets.firstIndex(of: confirmed)
                else { throw StreamPresetError.changed }
            presets[index] = preset
        } else {
            guard !presets.contains(where: { $0.id == preset.id }) else { throw StreamPresetError.duplicate }
            guard presets.count < Self.capacity else { throw StreamPresetError.full }
            presets.append(preset)
        }
        return try persist(presets)
    }

    func remove(_ confirmed: Record) throws -> [Record] {
        var presets = try read()
        guard let index = presets.firstIndex(of: confirmed) else { throw StreamPresetError.changed }
        presets.remove(at: index)
        return try persist(presets)
    }

    private func persist(_ presets: [Record]) throws -> [Record] {
        if presets.isEmpty {
            defaults.removeObject(forKey: Self.key)
        } else {
            let data = try JSONEncoder().encode(Archive(version: Self.version, presets: presets))
            guard data.count <= Self.maxBytes else { throw StreamPresetError.invalidName }
            defaults.set(data, forKey: Self.key)
        }
        return presets
    }
}
