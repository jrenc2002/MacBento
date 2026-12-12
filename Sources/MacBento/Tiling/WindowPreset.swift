/**
 * [INPUT]: 面板传入用户命名的 WindowGrid。UserDefaults 提供独立的分屏偏好键。
 * [OUTPUT]: WindowPresetStore 按需读取有序预设。替换和删除时复核用户确认的旧记录。
 * [POS]: Tiling 的存储边界。只保存名称与相对行列。存档异常时拒绝改写。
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
        let presets: [WindowPreset]
    }

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func read() throws -> [WindowPreset] {
        guard let stored = defaults.object(forKey: Self.key) else { return [] }
        guard let data = stored as? Data, data.count <= Self.maxBytes,
              let archive = try? JSONDecoder().decode(Archive.self, from: data),
              archive.version == Self.version, archive.presets.count <= Self.capacity,
              archive.presets.allSatisfy(\.validName),
              Set(archive.presets.map(\.id)).count == archive.presets.count else {
            throw WindowPresetError.unreadable
        }
        return archive.presets
    }

    func save(_ preset: WindowPreset, replacing confirmed: WindowPreset? = nil) throws -> [WindowPreset] {
        guard preset.validName else { throw WindowPresetError.name }
        var current = try read()
        if let confirmed {
            guard confirmed.id == preset.id, let index = current.firstIndex(of: confirmed) else {
                throw WindowPresetError.changed
            }
            current[index] = preset
        } else {
            guard !current.contains(where: { $0.id == preset.id }) else { throw WindowPresetError.changed }
            guard current.count < Self.capacity else { throw WindowPresetError.full }
            current.append(preset)
        }
        return try persist(current)
    }

    func remove(_ confirmed: WindowPreset) throws -> [WindowPreset] {
        var current = try read()
        guard let index = current.firstIndex(of: confirmed) else { throw WindowPresetError.changed }
        current.remove(at: index)
        return try persist(current)
    }

    private func persist(_ presets: [WindowPreset]) throws -> [WindowPreset] {
        if presets.isEmpty {
            defaults.removeObject(forKey: Self.key)
        } else {
            let data = try JSONEncoder().encode(Archive(version: Self.version, presets: presets))
            guard data.count <= Self.maxBytes else { throw WindowPresetError.name }
            defaults.set(data, forKey: Self.key)
        }
        return presets
    }
}
