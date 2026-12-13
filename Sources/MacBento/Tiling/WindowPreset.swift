/**
 * [INPUT]: 面板传入命名网格和八个拖动区域的选择。UserDefaults 提供独立的分屏偏好键。
 * [OUTPUT]: WindowPresetStore 按需解析预设和区域。保存前比对旧记录，删除时同步关闭引用它的区域。
 * [POS]: Tiling 的存储边界。预设和区域引用共用一份存档。无自定区域时保留旧格式，损坏时拒绝改写。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct WindowPreset: Equatable, Identifiable, Codable {
    static let maxNameLength = 40
    let name: String
    let grid: WindowGrid
    var id: String { name.lowercased() }
    var summary: String { "\(grid.columns) 列 × \(grid.rows) 行 · \(grid.summary)" }

    init(name: String, grid: WindowGrid) throws {
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.grid = grid
        guard validName else { throw WindowPresetError.name }
    }

    fileprivate var validName: Bool {
        !name.isEmpty && name.count <= Self.maxNameLength &&
            name == name.trimmingCharacters(in: .whitespacesAndNewlines) &&
            name.rangeOfCharacter(from: .newlines) == nil && !name.utf8.contains { $0 < 32 || $0 == 127 }
    }
}

enum WindowSnapBinding: Equatable {
    typealias Map = [WindowTile: Self]
    case disabled
    case preset(WindowPreset)

    // 未存此区域时沿用内置布局。预设名称不可为空，空标识只代表关闭。
    fileprivate var identifier: String {
        switch self {
        case .disabled: ""
        case .preset(let record): record.id
        }
    }

    static let areas: Set<WindowTile> = [
        .tileTopLeft, .tileTop, .tileTopRight, .tileLeft, .tileRight, .tileBottomLeft, .tileBottom, .tileBottomRight
    ]
}

private enum WindowPresetError: LocalizedError {
    case name, full, unreadable, changed

    var errorDescription: String? {
        switch self {
        case .name: "请填写 1 至 \(WindowPreset.maxNameLength) 字的单行名称。"
        case .full: "最多保存 \(WindowPresetStore.capacity) 条分屏预设。请先删除一条或替换同名预设。"
        case .unreadable: "无法读取分屏预设。原始数据已保留。"
        case .changed: "已存预设发生变化。请重新选择。"
        }
    }
}

struct WindowPresetStore {
    static let key = "tiling.gridPresets"
    static let capacity = 32
    private static let maxBytes = 256 * 1024
    private static let version = 1
    private let defaults: UserDefaults

    private struct Archive: Codable {
        let version: Int
        var presets: [WindowPreset]
        var bindings: [String: String]?

        func resolved() throws -> WindowSnapBinding.Map {
            var result: WindowSnapBinding.Map = [:]
            for (key, id) in bindings ?? [:] {
                guard let tile = WindowTile(rawValue: key), WindowSnapBinding.areas.contains(tile) else {
                    throw WindowPresetError.unreadable
                }
                if id.isEmpty {
                    result[tile] = .disabled
                } else if let record = presets.first(where: { $0.id == id }) {
                    result[tile] = .preset(record)
                } else {
                    throw WindowPresetError.unreadable
                }
            }
            return result
        }
    }

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private func archive() throws -> (value: Archive, bindings: WindowSnapBinding.Map) {
        guard let stored = defaults.object(forKey: Self.key) else {
            return (Archive(version: Self.version, presets: []), [:])
        }
        guard let data = stored as? Data, data.count <= Self.maxBytes,
              let archive = try? JSONDecoder().decode(Archive.self, from: data),
              archive.version == Self.version, archive.presets.count <= Self.capacity,
              archive.presets.allSatisfy(\.validName),
              Set(archive.presets.map(\.id)).count == archive.presets.count else {
            throw WindowPresetError.unreadable
        }
        return (archive, try archive.resolved())
    }

    func read() throws -> [WindowPreset] { try archive().value.presets }

    func bindings() throws -> WindowSnapBinding.Map { try archive().bindings }

    func saveBindings(_ choices: WindowSnapBinding.Map, replacing previous: WindowSnapBinding.Map) throws {
        let loaded = try archive()
        guard loaded.bindings == previous else { throw WindowPresetError.changed }
        var current = loaded.value
        current.bindings = choices.isEmpty ? nil : Dictionary(uniqueKeysWithValues: choices.map {
            ($0.key.rawValue, $0.value.identifier)
        })
        guard (try? current.resolved()) == choices else { throw WindowPresetError.changed }
        _ = try persist(current)
    }

    func save(_ preset: WindowPreset, replacing confirmed: WindowPreset? = nil) throws -> [WindowPreset] {
        guard preset.validName else { throw WindowPresetError.name }
        var current = try archive().value
        if let confirmed {
            guard confirmed.id == preset.id, let index = current.presets.firstIndex(of: confirmed) else {
                throw WindowPresetError.changed
            }
            current.presets[index] = preset
        } else {
            guard !current.presets.contains(where: { $0.id == preset.id }) else { throw WindowPresetError.changed }
            guard current.presets.count < Self.capacity else { throw WindowPresetError.full }
            current.presets.append(preset)
        }
        return try persist(current)
    }

    func remove(_ confirmed: WindowPreset) throws -> [WindowPreset] {
        var current = try archive().value
        guard let index = current.presets.firstIndex(of: confirmed) else { throw WindowPresetError.changed }
        current.presets.remove(at: index)
        current.bindings = current.bindings?.mapValues { $0 == confirmed.id ? WindowSnapBinding.disabled.identifier : $0 }
        return try persist(current)
    }

    private func persist(_ archive: Archive) throws -> [WindowPreset] {
        if archive.presets.isEmpty && archive.bindings == nil {
            defaults.removeObject(forKey: Self.key)
        } else {
            let data = try JSONEncoder().encode(archive)
            guard data.count <= Self.maxBytes else { throw WindowPresetError.name }
            defaults.set(data, forKey: Self.key)
        }
        return archive.presets
    }
}
