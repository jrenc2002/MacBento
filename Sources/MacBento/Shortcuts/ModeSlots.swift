/**
 * [INPUT]: 屏幕 UUID、现有星标模式及其包含刷新率的完整编号。
 * [OUTPUT]: ModeSlots 读写五个独立收藏位。ModeSlotPicker 只列出当前设备可用的星标模式。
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
                Text("模式暂不可用").tag(Optional(saved)).disabled(true)
            }
            ForEach(modes) { mode in
                Text(mode.title + " · " + mode.rate).tag(Optional(mode.id))
            }
        }
    }
}
