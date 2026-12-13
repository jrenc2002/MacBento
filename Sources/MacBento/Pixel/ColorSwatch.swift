/**
 * [INPUT]: PixelPanel 提供用户提交的单行名称与已选 sRGB 色值。偏好域由取色页或离线测试提供。
 * [OUTPUT]: ColorSwatchStore 按保存顺序读取常用颜色。写入前重读，拒绝重名、过期删除和损坏存档。
 * [POS]: Pixel 的持久化边界。独立版本键只存名称与六位 HEX，不访问最近记录、来源图片或剪贴板。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct ColorSwatch: Identifiable, Equatable {
    let name: String
    let color: PixelColor
    var id: String { name.lowercased() }

    init(name: String, color: PixelColor) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.utf8.count <= 512, trimmed.count <= 40,
              trimmed.rangeOfCharacter(from: .newlines) == nil,
              !trimmed.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) else {
            throw SwatchError.name
        }
        self.name = trimmed
        self.color = color
    }
}

private enum SwatchError: LocalizedError {
    case name, duplicate, full, changed, unreadable

    var errorDescription: String? {
        switch self {
        case .name: "请输入 1 至 40 字的单行名称。"
        case .duplicate: "已有同名颜色。请换一个名称。"
        case .full: "最多保存 \(ColorSwatchStore.capacity) 个常用颜色。请先删除一个。"
        case .changed: "此颜色已更改。请重新选择。"
        case .unreadable: "无法读取常用颜色。已保留原始数据。"
        }
    }
}

struct ColorSwatchStore {
    static let key = "pixel.swatches.v1"
    static let capacity = 32
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func read() throws -> [ColorSwatch] {
        guard let raw = defaults.object(forKey: Self.key) else { return [] }
        guard let rows = raw as? [[String: String]], rows.count <= Self.capacity else {
            throw SwatchError.unreadable
        }
        var ids = Set<String>()
        return try rows.map { row in
            guard row.count == 2, let name = row["name"], let hex = row["hex"],
                  hex.utf8.count == 7, let color = PixelColor(hex), color.hex == hex,
                  let entry = try? ColorSwatch(name: name, color: color), entry.name == name,
                  ids.insert(entry.id).inserted else { throw SwatchError.unreadable }
            return entry
        }
    }

    func save(_ entry: ColorSwatch) throws -> [ColorSwatch] {
        var entries = try read()
        guard !entries.contains(where: { $0.id == entry.id }) else { throw SwatchError.duplicate }
        guard entries.count < Self.capacity else { throw SwatchError.full }
        entries.append(entry)
        return persist(entries)
    }

    func remove(_ entry: ColorSwatch) throws -> [ColorSwatch] {
        var entries = try read()
        guard let index = entries.firstIndex(of: entry) else { throw SwatchError.changed }
        entries.remove(at: index)
        return persist(entries)
    }

    private func persist(_ entries: [ColorSwatch]) -> [ColorSwatch] {
        if entries.isEmpty {
            defaults.removeObject(forKey: Self.key)
        } else {
            defaults.set(entries.map { ["name": $0.name, "hex": $0.color.hex] }, forKey: Self.key)
        }
        return entries
    }
}
