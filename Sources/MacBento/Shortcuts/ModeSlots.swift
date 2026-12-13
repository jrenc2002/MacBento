/**
 * [INPUT]: 屏幕 UUID、现有星标模式及其包含刷新率的完整编号。
 * [OUTPUT]: ModeSlots 读写星标和五个独立编号，按存档还原缺席标签。ModeSlotPicker 仅允许选择当前可用星标。
 * [POS]: 仅保存用户指定的编号。模式暂时缺失时保留选择，取消星标时清除所有对应位置。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct ModeSlots {
    static let range = 1...5
    let uuid: String
    let defaults: UserDefaults

    init(uuid: String, defaults: UserDefaults = .standard) {
        self.uuid = uuid
        self.defaults = defaults
    }

    func key(_ slot: Int) -> String { "mode.slot.\(uuid).\(slot)" }

    subscript(slot: Int) -> String? {
        get { Self.range.contains(slot) ? defaults.string(forKey: key(slot)) : nil }
        nonmutating set {
            guard Self.range.contains(slot) else { return }
            if let newValue { defaults.set(newValue, forKey: key(slot)) }
            else { defaults.removeObject(forKey: key(slot)) }
        }
    }

    // MARK: - 右键指定编号。先收藏再编号，换位保留此前的星标。
    func assign(_ mode: DisplayMode, to slot: Int, on screen: DisplayInfo) -> Set<String>? {
        guard screen.uuid == uuid, !uuid.isEmpty, Self.range.contains(slot), screen.modes.contains(mode) else { return nil }
        var saved = Set(defaults.stringArray(forKey: screen.favoriteKey) ?? [])
        if saved.insert(mode.id).inserted { defaults.set(Array(saved), forKey: screen.favoriteKey) }
        self[slot] = mode.id
        return saved
    }

    func toggle(_ id: String, on screen: DisplayInfo) -> Set<String> {
        var saved = Set(defaults.stringArray(forKey: screen.favoriteKey) ?? [])
        guard screen.uuid == uuid else { return saved }
        if !saved.insert(id).inserted {
            saved.remove(id)
            remove(id)
        }
        defaults.set(Array(saved), forKey: screen.favoriteKey)
        return saved
    }

    // 旧存档的完整编号仅供显示。试用必须另从当前屏幕查找完全相同的模式。
    static func savedMode(_ id: String) -> DisplayMode? {
        let parts = id.split(omittingEmptySubsequences: false) { $0 == "x" || $0 == "-" }
        guard parts.count == 5,
              let width = Int(parts[0]), let height = Int(parts[1]),
              let pixels = Int(parts[2]), let lines = Int(parts[3]), let rate = Int(parts[4]),
              min(width, height, pixels, lines) > 0, rate >= 0 else { return nil }
        let mode = DisplayMode(width: width, height: height, pixelWidth: pixels, pixelHeight: lines, milliHz: rate)
        return mode.id == id ? mode : nil
    }

    static func label(_ mode: DisplayMode) -> String {
        "\(mode.title) · \(mode.rate) · 渲染 \(mode.pixels)"
    }

    static func unavailable(_ id: String) -> String {
        savedMode(id).map { label($0) + " · 暂不可用" } ?? "模式暂不可用"
    }

    func remove(_ id: String) {
        for slot in Self.range where self[slot] == id { self[slot] = nil }
    }
}

struct ModeSlotPicker: View {
    let slot: Int
    let modes: [DisplayMode]
    @AppStorage private var saved: String?

    init(uuid: String, slot: Int, modes: [DisplayMode]) {
        self.slot = slot
        self.modes = modes
        _saved = AppStorage(ModeSlots(uuid: uuid).key(slot))
    }

    var body: some View {
        Picker("收藏 \(slot)", selection: $saved) {
            Text("未指定").tag(String?.none)
            if let saved, !modes.contains(where: { $0.id == saved }) {
                Text(ModeSlots.unavailable(saved)).tag(Optional(saved)).disabled(true)
            }
            ForEach(modes) { mode in
                Text(mode.title + " · " + mode.rate).tag(Optional(mode.id))
            }
        }
    }
}
