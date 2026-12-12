/**
 * [INPUT]: 解析 get、set 的设备选择、属性和数值。复用活动桌面与内建屏恢复入口。
 * [OUTPUT]: DisplayRequest 保留查询顺序。写入请求只接受一个明确目标和一项硬件设置。
 * [POS]: 参数校验先于屏幕访问，避免解析到一半就写入。MCP 不经过此入口。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation
import CoreGraphics

// MARK: - 离线屏幕只有身份，不能借用上次连接时的分辨率或硬件值。
final class CommandDisplay {
    let endpoint: DisplayEndpoint
    let desktop: DisplayInfo?
    private var backlight: AppleBrightnessReport?

    // 一次查询内的尼特、环境光与自动亮度共享同一份快照。
    @MainActor
    func brightnessReport() async throws -> AppleBrightnessReport {
        if let backlight { return backlight }
        guard let desktop else { throw HardwareError.noDevice }
        let report = try await DisplayHardware.appleBrightnessReport(for: desktop.id)
        backlight = report
        return report
    }

    init(_ desktop: DisplayInfo) {
        self.desktop = desktop
        endpoint = DisplayEndpoint(id: desktop.id, uuid: desktop.uuid, name: desktop.name)
    }

    init(_ panel: BuiltInRecovery) {
        desktop = nil
        endpoint = panel.target
    }
}

enum DisplayTarget: Equatable {
    case main, secondary, all, mouse, id(UInt32), uuid(String), name(String), contains(String), script(String)
    case vendor(UInt32), model(UInt32), serial(UInt32)

    func matching(_ devices: [CommandDisplay]) throws -> [CommandDisplay] {
        let cursor = self == .mouse ? CGEvent(source: nil)?.location : nil
        let matches = devices.filter { device in
            let screen = device.endpoint
            switch self {
            case .main: return device.desktop?.primary == true
            case .secondary: return device.desktop?.primary == false
            case .all: return true
            case .mouse:
                guard let cursor, device.desktop != nil else { return false }
                return CGDisplayBounds(screen.id).contains(cursor)
            case .id(let id): return screen.id == id
            case .uuid(let uuid): return screen.uuid.caseInsensitiveCompare(uuid) == .orderedSame
            case .name(let name): return screen.name == name
            case .contains(let text): return screen.name.localizedCaseInsensitiveContains(text)
            case .vendor(let value): return CGDisplayVendorNumber(screen.id) == value
            case .model(let value): return CGDisplayModelNumber(screen.id) == value
            case .serial(let value): return CGDisplaySerialNumber(screen.id) == value
            case .script(let selector):
                return screen.uuid.caseInsensitiveCompare(selector) == .orderedSame || selector == String(screen.id)
            }
        }
        guard !matches.isEmpty else { throw HardwareError.noDevice }
        return matches
    }

    func select(_ screens: [DisplayInfo], requireUnique: Bool = false) throws -> [DisplayInfo] {
        let matches = try matching(screens.map(CommandDisplay.init))
        if requireUnique && matches.count != 1 { throw HardwareError.ambiguous }
        return matches.compactMap(\.desktop)
    }
}

enum DisplayWrite: Equatable {
    case level(DDCFeature, Double)
    case mute(Bool), autoBrightness(Bool)
    case input(UInt16)

    init?(_ key: String, _ text: String) {
        switch key {
        case "mute", "autobrightness":
            guard text == "on" || text == "off" else { return nil }
            self = key == "mute" ? .mute(text == "on") : .autoBrightness(text == "on")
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
        case .autoBrightness(let value): try await DisplayHardware.setAutoBrightness(value, for: screen.id)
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
            case ("displaywithmouse", nil): choice = .mouse
            case ("vendor", let text?), ("model", let text?), ("serial", let text?):
                guard let number = UInt32(text), number != 0 else { return nil }
                switch key {
                case "vendor": choice = .vendor(number)
                case "model": choice = .model(number)
                default: choice = .serial(number)
                }
            case ("displayid", let text?):
                guard let id = UInt32(text), id > 0 else { return nil }
                choice = .id(id)
            case ("uuid", let uuid?): choice = .uuid(uuid)
            case ("name", let name?), ("originalname", let name?): choice = .name(name)
            case ("namelike", let text?), ("originalnamelike", let text?), ("n", let text?): choice = .contains(text)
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
        let desktops = DisplayCatalog.screens(includeModes: includeModes)
        if let write {
            let screens = try target.select(desktops, requireUnique: true)
            try await write.submit(to: screens[0])
            return #"{"submitted":true}"#
        }
        let panel = target == .main || target == .secondary || target == .mouse
            ? nil : AdvancedDisplayAPI.missingBuiltIn(among: desktops)
        return try await read(desktops: desktops, panel: panel)
    }

    @MainActor
    func read(desktops: [DisplayInfo], panel: BuiltInRecovery?) async throws -> String {
        var devices = desktops.map(CommandDisplay.init)
        if let panel { devices.append(CommandDisplay(panel)) }
        var output = [String]()
        for device in try target.matching(devices) {
            for property in properties { output.append(try await property.read(device)) }
        }
        return output.joined(separator: ",")
    }
}
