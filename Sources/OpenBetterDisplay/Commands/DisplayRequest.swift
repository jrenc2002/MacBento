/**
 * [INPUT]: 解析 get、set 的设备选择、属性和数值。DisplayInfo 提供设备身份。
 * [OUTPUT]: DisplayRequest 保留查询顺序。写入请求只接受一个明确目标和一项硬件设置。
 * [POS]: 参数校验先于屏幕访问，避免解析到一半就写入。MCP 不经过此入口。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

enum DisplayTarget: Equatable {
    case main, secondary, all, id(UInt32), uuid(String), name(String), contains(String), script(String)

    func select(_ screens: [DisplayInfo], requireUnique: Bool = false) throws -> [DisplayInfo] {
        let matches = screens.filter { screen in
            switch self {
            case .main: screen.primary
            case .secondary: !screen.primary
            case .all: true
            case .id(let id): screen.id == id
            case .uuid(let uuid): screen.uuid.caseInsensitiveCompare(uuid) == .orderedSame
            case .name(let name): screen.name == name
            case .contains(let text): screen.name.localizedCaseInsensitiveContains(text)
            case .script(let selector):
                screen.uuid.caseInsensitiveCompare(selector) == .orderedSame || selector == String(screen.id)
            }
        }
        guard !matches.isEmpty else { throw HardwareError.noDevice }
        if requireUnique && matches.count != 1 { throw HardwareError.ambiguous }
        return matches
    }
}

enum DisplayWrite: Equatable {
    case level(DDCFeature, Double)
    case mute(Bool)
    case input(UInt16)

    init?(_ key: String, _ text: String) {
        switch key {
        case "mute":
            guard text == "on" || text == "off" else { return nil }
            self = .mute(text == "on")
        case "changeinputsource", "input":
            guard let code = UInt16(text), (1...255).contains(code) else { return nil }
            self = .input(code)
        default:
            let percent = text.hasSuffix("%")
            guard let feature = DisplayProperty.levels[key],
                  let number = Double(percent ? String(text.dropLast()) : text) else { return nil }
            let fraction = percent ? number / 100 : number
            guard (0...1).contains(fraction) else { return nil }
            self = .level(feature, fraction)
        }
    }

    func submit(to screen: DisplayInfo) async throws {
        guard DisplayCatalog.identity(screen.id) == screen.uuid else { throw HardwareError.noDevice }
        switch self {
        case .mute(let value): try await DisplayHardware.setMuted(value, for: screen.id)
        case .input(let code): try await DisplayHardware.selectInput(code, for: screen.id)
        case .level(let feature, let fraction):
            try await DisplayHardware.setLevel(fraction, feature: feature, for: screen.id)
        }
    }
}

struct DisplayRequest: Equatable {
    let target: DisplayTarget
    let properties: [DisplayProperty]
    let write: DisplayWrite?

    init?(reading keys: [String], from target: DisplayTarget) {
        let properties = keys.compactMap { DisplayProperty(key: $0.lowercased()) }
        guard !keys.isEmpty, properties.count == keys.count else { return nil }
        self.target = target
        self.properties = properties
        write = nil
    }

    init?(_ args: [String]) {
        guard let operation = args.first, operation == "get" || operation == "set" else { return nil }
        var target: DisplayTarget?
        var properties = [DisplayProperty]()
        var fields = [(String, String?)]()
        var vcp: UInt8?
        var explicitValue: String?
        for token in args.dropFirst() {
            guard token.hasPrefix("-") else { return nil }
            let pair = token.dropFirst(token.hasPrefix("--") ? 2 : 1)
                .split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard let key = pair.first?.lowercased(), !key.isEmpty else { return nil }
            let value = pair.count == 2 ? String(pair[1]) : nil
            guard value != "" else { return nil }
            let choice: DisplayTarget
            switch (key, value) {
            case ("displaywithmainstatus", nil): choice = .main
            case ("displaywithnonmainstatus", nil): choice = .secondary
            case ("displayid", let text?):
                guard let id = UInt32(text), id > 0 else { return nil }
                choice = .id(id)
            case ("uuid", let uuid?): choice = .uuid(uuid)
            case ("name", let name?), ("originalname", let name?): choice = .name(name)
            case ("namelike", let text?), ("n", let text?): choice = .contains(text)
            case ("value", let text?) where operation == "set":
                guard explicitValue == nil else { return nil }
                explicitValue = text
                continue
            case ("vcp", let text?) where operation == "get":
                guard vcp == nil, let code = DisplayProperty.vcpCode(text) else { return nil }
                vcp = code
                continue
            default:
                fields.append((key, value))
                continue
            }
            guard target == nil else { return nil }
            target = choice
        }

        if operation == "set" {
            guard let target, fields.count == 1, let (key, local) = fields.first,
                  (local == nil) != (explicitValue == nil), let value = local ?? explicitValue,
                  let write = DisplayWrite(key, value) else { return nil }
            self.target = target
            self.properties = []
            self.write = write
            return
        }

        for (key, value) in fields {
            if key == "ddc", value == nil, let code = vcp {
                properties.append(.ddc(code))
                vcp = nil
            } else if key == "identifier", let value, let field = DisplayProperty.identifier(value) {
                properties.append(field)
            } else {
                guard value == nil, let property = DisplayProperty(key: key) else { return nil }
                properties.append(property)
            }
        }
        guard !properties.isEmpty, vcp == nil else { return nil }
        self.target = target ?? (properties == [.identifiers] ? .all : .main)
        self.properties = properties
        self.write = nil
    }

    @MainActor
    func execute() async throws -> String {
        let includeModes = properties.contains(.modes) || properties.contains(.rates)
        let screens = try target.select(DisplayCatalog.screens(includeModes: includeModes), requireUnique: write != nil)
        if let write {
            try await write.submit(to: screens[0])
            return #"{"submitted":true}"#
        }
        var output = [String]()
        for screen in screens {
            for property in properties {
                output.append(try await property.read(screen))
            }
        }
        return output.joined(separator: ",")
    }
}
