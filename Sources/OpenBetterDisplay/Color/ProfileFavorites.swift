/**
 * [INPUT]: 设备 UUID、用户偏好和 ColorSync 枚举的已安装显示配置。
 * [OUTPUT]: ProfileFavorites 保存五个独立槽位，区分空槽、失效文件和可用配置。
 * [POS]: Color 与命令行共用收藏规则。记录文件路径，切换前重新验证安装状态。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct ProfileFavorites {
    static let slots = 1...5
    private let displayUUID: String
    private let defaults: UserDefaults

    struct Row: Identifiable {
        let id: Int
        let saved: URL?
        let profile: DisplayProfile?
        let isCurrent: Bool
    }

    // 仅在刷新时解析文件。倒计时与滑块重绘时复用结果。
    func rows(installed: [DisplayProfile], current: URL?) -> [Row] {
        let saved = urls()
        return Self.slots.map { slot in
            let profile = saved[slot].flatMap { Self.resolve($0, installed: installed) }
            let active = profile.map { profile in
                current.map { ProfileSelection.custom($0).matches(.custom(profile.id)) } ?? false
            } ?? false
            return Row(id: slot, saved: saved[slot], profile: profile, isCurrent: active)
        }
    }

    enum Issue: LocalizedError {
        case invalidSlot, unavailable, cannotRestore

        var errorDescription: String? {
            switch self {
            case .invalidSlot: return "请选择此屏幕的第 1 至 5 个收藏位。"
            case .unavailable: return "配置未安装或文件不可读。请重新安装或替换收藏。"
            case .cannotRestore: return "原配置文件不可读。请先切换到可用配置。"
            }
        }
    }

    init(displayUUID: String, defaults: UserDefaults = .standard) {
        self.displayUUID = displayUUID.uppercased()
        self.defaults = defaults
    }

    private func key(_ slot: Int) -> String { "color.favorite.\(displayUUID).\(slot)" }

    func urls() -> [Int: URL] {
        guard !displayUUID.isEmpty else { return [:] }
        var result = [Int: URL]()
        for slot in Self.slots {
            if let path = defaults.string(forKey: key(slot)), path.hasPrefix("/") {
                result[slot] = URL(fileURLWithPath: path, isDirectory: false)
            }
        }
        return result
    }

    func available(in slot: Int, installed: [DisplayProfile]) -> DisplayProfile? {
        guard let url = urls()[slot] else { return nil }
        return Self.resolve(url, installed: installed)
    }

    static func resolve(_ url: URL, installed: [DisplayProfile]) -> DisplayProfile? {
        guard url.isFileURL else { return nil }
        let path = url.resolvingSymlinksInPath().path
        return installed.first { profile in
            profile.id.isFileURL && profile.id.resolvingSymlinksInPath().path == path &&
                ProfileSelection.custom(profile.id).isReadable
        }
    }

    func save(_ url: URL, in slot: Int, installed: [DisplayProfile]) throws {
        guard !displayUUID.isEmpty, Self.slots.contains(slot) else { throw Issue.invalidSlot }
        guard let profile = Self.resolve(url, installed: installed) else { throw Issue.unavailable }
        defaults.set(profile.id.resolvingSymlinksInPath().path, forKey: key(slot))
    }

    func clear(_ slot: Int) throws {
        guard !displayUUID.isEmpty, Self.slots.contains(slot) else { throw Issue.invalidSlot }
        defaults.removeObject(forKey: key(slot))
    }
}
