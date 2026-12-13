/**
 * [INPUT]: ToneSettings 提供滑块范围。ColorController 提供当前软件亮度、调色参数和上次切换前的值。
 * [OUTPUT]: ColorPresetStore 按屏幕 UUID 保存命名预设。ColorPresetChange 在写屏前验证本次目标和撤销点。
 * [POS]: Color 的本机偏好边界。原始曲线、暂停状态、系统配置与撤销点不落盘。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct ColorPresetValues: Equatable, Codable {
    var brightness = 1.0
    var tone = ToneSettings()
    var isValid: Bool { (0...1).contains(brightness) && tone.isValid }
}

struct ColorPreset: Codable, Equatable, Identifiable {
    let name: String
    let values: ColorPresetValues
    var id: String { name.lowercased() }

    fileprivate var validName: Bool {
        (1...40).contains(name.count) && name.utf8.count <= 512 &&
            name == name.trimmingCharacters(in: .whitespacesAndNewlines) &&
            name.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil
    }

    init(name: String, values: ColorPresetValues) throws {
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.values = values
        guard validName else { throw ColorPresetIssue.name }
        guard values.isValid else { throw ColorPresetIssue.invalid }
    }
}

enum ColorPresetIssue: LocalizedError {
    case name, duplicate, full, unreadable, changed, invalid, display, write

    var errorDescription: String? {
        switch self {
        case .name: "请填写 1 至 40 字的单行名称。"
        case .duplicate: "此屏幕已有同名预设，请换个名称。"
        case .full: "每台屏幕最多保存 \(ColorPresetStore.capacity) 条预设。请先删除一条。"
        case .unreadable: "无法读取色彩预设，已保留原始数据。"
        case .changed: "色彩预设已经更改。请重新选择。"
        case .invalid: "参数超出滑块范围，未改动屏幕。"
        case .display: "请先结束色彩试用，并确认此屏幕仍有独立桌面。"
        case .write: "系统无法写入校色曲线。已保留原来的软件亮度。"
        }
    }
}

// MARK: - 写入成功后才替换撤销点。撤销本身不再创建下一条历史。

struct ColorPresetChange {
    enum Action { case apply(ColorPresetValues), undo }
    let next: ColorPresetValues
    let undo: ColorPresetValues?

    init(_ action: Action, current: ColorPresetValues, previous: ColorPresetValues?) throws {
        switch action {
        case .apply(let values):
            next = values
            undo = values == current ? previous : current
        case .undo:
            guard let previous else { throw ColorPresetIssue.changed }
            next = previous
            undo = nil
        }
        guard current.isValid, next.isValid else { throw ColorPresetIssue.invalid }
    }

    func commit(suspended: Bool, writeTone: (ToneAdjustment) -> Bool, setShade: (Double) -> Void) throws {
        guard writeTone(ToneAdjustment(settings: next.tone, suspended: suspended)) else {
            throw ColorPresetIssue.write
        }
        setShade(next.brightness)
    }
}

// MARK: - 只在进入色彩页和用户操作时读取。修改前核对已显示的完整记录。

struct ColorPresetStore {
    static let capacity = 32
    let displayUUID: String
    private let defaults: UserDefaults
    var key: String { "color.presets." + displayUUID }

    private struct Archive: Codable {
        let version: Int
        let presets: [ColorPreset]
    }

    init(displayUUID: String, defaults: UserDefaults = .standard) {
        self.displayUUID = displayUUID.uppercased()
        self.defaults = defaults
    }

    func read() throws -> [ColorPreset] {
        guard UUID(uuidString: displayUUID) != nil else { throw ColorPresetIssue.display }
        guard let stored = defaults.object(forKey: key) else { return [] }
        guard let data = stored as? Data, data.count <= 256 * 1024,
              let archive = try? JSONDecoder().decode(Archive.self, from: data),
              archive.version == 1, archive.presets.count <= Self.capacity,
              archive.presets.allSatisfy({ $0.validName && $0.values.isValid }),
              Set(archive.presets.map(\.id)).count == archive.presets.count else {
            throw ColorPresetIssue.unreadable
        }
        return archive.presets
    }

    func save(_ preset: ColorPreset, replacing confirmed: ColorPreset? = nil) throws -> [ColorPreset] {
        guard preset.validName else { throw ColorPresetIssue.name }
        guard preset.values.isValid else { throw ColorPresetIssue.invalid }
        var records = try read()
        guard !records.contains(where: { $0.id == preset.id && $0 != confirmed }) else {
            throw ColorPresetIssue.duplicate
        }
        if let confirmed {
            guard let index = records.firstIndex(of: confirmed) else { throw ColorPresetIssue.changed }
            records[index] = preset
        } else {
            guard records.count < Self.capacity else { throw ColorPresetIssue.full }
            records.append(preset)
        }
        return try persist(records)
    }

    func remove(_ preset: ColorPreset) throws -> [ColorPreset] {
        var records = try read()
        guard let index = records.firstIndex(of: preset) else { throw ColorPresetIssue.changed }
        records.remove(at: index)
        return try persist(records)
    }

    private func persist(_ records: [ColorPreset]) throws -> [ColorPreset] {
        if records.isEmpty {
            defaults.removeObject(forKey: key)
        } else {
            let data = try JSONEncoder().encode(Archive(version: 1, presets: records))
            defaults.set(data, forKey: key)
        }
        return records
    }
}
