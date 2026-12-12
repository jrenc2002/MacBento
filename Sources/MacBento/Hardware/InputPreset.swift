/**
 * [INPUT]: DDCInput 提供手动编号。DDCCapabilities 提供设备声明。DisplayCatalog 与 AdvancedDisplayAPI 核实外屏。
 * [OUTPUT]: InputPresets 分开自定、声明和手动列表。InputPresetStore 按 UUID 校验并替换整份设置。
 * [POS]: 硬件页与菜单共用选择边界。保存不写设备。确认切换后复核屏幕、选项和存档，再进入硬件队列。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct InputPreset: Codable, Equatable, Identifiable {
    enum Icon: String, Codable, CaseIterable {
        case display, desktopcomputer, laptopcomputer, gamecontroller, tv, cable = "cable.connector"

        var title: String {
            switch self {
            case .display: "显示器"
            case .desktopcomputer: "台式机"
            case .laptopcomputer: "笔记本"
            case .gamecontroller: "游戏机"
            case .tv: "电视"
            case .cable: "连接线"
            }
        }
    }

    let code: UInt16
    var name = ""
    var icon: Icon = .display
    var group = 1
    var id: UInt16 { code }
    var symbol: String { icon.rawValue }
    var hex: String { String(format: "0x%02X", code) }
    var title: String {
        let label = name.isEmpty ? DDCInput.name(code) : name
        return label.hasSuffix(hex) ? label : "\(label) · \(hex)"
    }

    static func parse(_ text: String) -> UInt16? {
        let value = text.trimmingCharacters(in: .whitespaces)
        let hex = value.lowercased().hasPrefix("0x")
        let digits = value.dropFirst(hex ? 2 : 0)
        guard digits.allSatisfy(\.isHexDigit), let code = UInt16(digits, radix: hex ? 16 : 10),
              (1...255).contains(code) else { return nil }
        return code
    }
}

enum InputPresetError: LocalizedError {
    case name, code, group, changed, unreadable

    var errorDescription: String? {
        switch self {
        case .name: "名称最多 40 个字，不能换行。留空使用标准名称。"
        case .code: "编号须在 1 至 255 之间，且不能重复。"
        case .group: "请选择隐藏或第 1 至 4 组。"
        case .changed: "输入源列表已改变。请重新读取后再操作。"
        case .unreadable: "无法读取输入源列表。原始数据已保留。"
        }
    }
}

struct InputPresets: Codable, Equatable {
    let uuid: String
    var enabled = false
    var entries: [InputPreset] = []

    // 第 0 组隐藏。菜单分组时保留同组原有顺序。
    var visible: [InputPreset] {
        guard enabled else { return [] }
        return (1...4).flatMap { group in entries.filter { $0.group == group } }
    }

    func choices(reported: [UInt16]?) -> [InputPreset] {
        if enabled { return visible }
        let codes = reported.flatMap { $0.isEmpty ? nil : $0 } ?? DDCInput.standard
        return codes.map { InputPreset(code: $0) }
    }

    func label(for code: UInt16) -> String {
        if enabled, let item = entries.first(where: { $0.code == code }) { return item.title }
        return InputPreset(code: code).title
    }

    mutating func setEnabled(_ active: Bool, reported: [UInt16]?) {
        if active, !enabled, entries.isEmpty { entries = choices(reported: reported) }
        enabled = active
    }

    func validate() throws {
        guard !uuid.isEmpty else { throw HardwareError.noDevice }
        guard entries.count <= 255, Set(entries.map(\.code)).count == entries.count,
              entries.allSatisfy({ (1...255).contains($0.code) }) else { throw InputPresetError.code }
        for item in entries {
            guard (0...4).contains(item.group) else { throw InputPresetError.group }
            guard item.name.count <= 40, item.name.utf8.count <= 512,
                  item.name.rangeOfCharacter(from: .controlCharacters) == nil,
                  item.name.rangeOfCharacter(from: .newlines) == nil,
                  item.name == item.name.trimmingCharacters(in: .whitespaces) else { throw InputPresetError.name }
        }
    }

    // MARK: - 复核用户确认时的名称和编号，拒绝重用另一台显示器的配置。
    func validateSelection(_ item: InputPreset, reported: [UInt16]?, current: Self) throws {
        guard current == self, choices(reported: reported).contains(item) else { throw InputPresetError.changed }
    }

    @MainActor static func checkDisplay(_ display: DisplayInfo) throws {
        guard !display.builtIn, DisplayCatalog.identity(display.id) == display.uuid,
              AdvancedDisplayAPI.isVirtual(display.id) == false else { throw HardwareError.noDevice }
        let matches = DisplayCatalog.screens(includeModes: false).filter { $0.uuid == display.uuid }
        guard matches.count <= 1 else { throw HardwareError.ambiguous }
        guard matches.first?.id == display.id else { throw HardwareError.noDevice }
    }

    @MainActor func select(_ item: InputPreset, on display: DisplayInfo, reported: [UInt16]? = nil) async throws {
        guard uuid == display.uuid else { throw HardwareError.noDevice }
        try validateSelection(item, reported: reported, current: InputPresetStore(uuid: uuid).read())
        try Self.checkDisplay(display)
        try await DisplayHardware.selectInput(item.code, for: display.id, expectedUUID: uuid)
    }
}

struct InputPresetStore {
    let uuid: String
    private let defaults: UserDefaults
    var key: String { "ddc.inputPresets." + uuid }

    init(uuid: String, defaults: UserDefaults = .standard) {
        self.uuid = uuid
        self.defaults = defaults
    }

    func read() throws -> InputPresets {
        guard !uuid.isEmpty else { throw HardwareError.noDevice }
        guard let stored = defaults.object(forKey: key) else { return InputPresets(uuid: uuid) }
        guard let data = stored as? Data, data.count <= 256 * 1024,
              let value = try? JSONDecoder().decode(InputPresets.self, from: data),
              value.uuid == uuid else { throw InputPresetError.unreadable }
        try value.validate()
        return value
    }

    func save(_ value: InputPresets, replacing original: InputPresets) throws {
        guard value.uuid == uuid, try read() == original else { throw InputPresetError.changed }
        try value.validate()
        if !value.enabled && value.entries.isEmpty {
            defaults.removeObject(forKey: key)
        } else {
            let data = try JSONEncoder().encode(value)
            guard data.count <= 256 * 1024 else { throw InputPresetError.name }
            defaults.set(data, forKey: key)
        }
    }
}
