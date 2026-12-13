/**
 * [INPUT]: 通过 AdvancedDisplayAPI 读取设备类别和系统 EDID。用 EDIDRecord 校验产品名。只有内屏缺少 EDID 时查询系统产品名。
 * [OUTPUT]: DisplayRequest 取条件交集。单查渲染位深只读当前模式。按编号读写时加载完整模式列表。仅主屏只读请求可略过副屏模式。JSON 输出沿用已验证的属性名和顺序。产品名筛选只用于查询。写入仍要求唯一桌面。HDR 与旋转须读回确认。输入源切换把 UUID 交给硬件队列。
 * [POS]: 按需采集镜像、坐标与识别数据。前后核对设备身份，防止复用编号时选错屏幕。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation
import CoreGraphics

// MARK: - 离线屏幕只有身份，不能借用上次连接时的分辨率或硬件值。
final class CommandDisplay {
    let endpoint: DisplayEndpoint
    let desktop: DisplayInfo?
    var builtIn: Bool { desktop?.builtIn ?? true }
    lazy var hardware = MonitorIdentity(display: endpoint.id)
    @MainActor lazy var virtual: Bool? = builtIn ? false : AdvancedDisplayAPI.isVirtual(endpoint.id)
    @MainActor lazy var references = AdvancedDisplayAPI.snapshot(endpoint.id)
    @MainActor lazy var sleepFlag: Int? = readOnline { Int(CGDisplayIsAsleep($0)) }
    @MainActor lazy var mirrorFlag: Int? = readOnline { Int(CGDisplayIsInMirrorSet($0)) }
    @MainActor lazy var bounds: CGRect? = readOnline { CGDisplayBounds($0) }
    @MainActor lazy var systemEDID: Data? = readOnline { AdvancedDisplayAPI.systemEDID($0) }
    @MainActor lazy var productName: String? = {
        guard desktop != nil else { return nil }
        guard let bytes = systemEDID else {
            return builtIn ? readOnline { AdvancedDisplayAPI.panelProductName($0) } : nil
        }
        guard let record = try? EDIDRecord(bytes),
              record.problems.isEmpty, record.vendor == hardware.vendor,
              record.product == hardware.product, record.serial == hardware.serial else { return nil }
        return record.name
    }()
    private var backlight: AppleBrightnessReport?

    // MARK: - 同一请求中的筛选和属性输出共享快照。系统编号会在重连后被复用。
    @MainActor
    private func readOnline<Value>(_ read: (CGDirectDisplayID) -> Value?) -> Value? {
        let id = endpoint.id
        func matches() -> Bool { DisplayCatalog.isOnline(id) && DisplayCatalog.identity(id) == endpoint.uuid }
        guard matches(), let value = read(id), matches() else { return nil }
        return value
    }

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
    case productName(String), productNameLike(String)
    case vendor(UInt32), model(UInt32), serial(UInt32)
    case builtIn(Bool), virtual(Bool), intersection([DisplayTarget])

    var needsPanel: Bool {
        switch self {
        case .main, .secondary, .mouse, .builtIn(false), .virtual(true), .productName, .productNameLike: false
        case .intersection(let criteria): criteria.allSatisfy(\.needsPanel)
        default: true
        }
    }

    @MainActor
    func matching(_ devices: [CommandDisplay]) throws -> [CommandDisplay] {
        if case let .intersection(criteria) = self {
            return try criteria.reduce(devices) { try $1.matching($0) }
        }
        let cursor = self == .mouse ? CGEvent(source: nil)?.location : nil
        let matches = devices.filter { device in
            let screen = device.endpoint
            switch self {
            case .main: return device.desktop?.primary == true
            case .secondary: return device.desktop?.primary == false
            case .all: return true
            case .builtIn(let value): return device.builtIn == value
            case .virtual(let value): return device.virtual == value
            case .intersection: return false
            case .mouse:
                guard let cursor, device.desktop != nil else { return false }
                return CGDisplayBounds(screen.id).contains(cursor)
            case .id(let id): return screen.id == id
            case .uuid(let uuid): return screen.uuid.caseInsensitiveCompare(uuid) == .orderedSame
            case .name(let name): return screen.name == name
            case .contains(let text): return screen.name.localizedCaseInsensitiveContains(text)
            case .productName(let name): return device.productName == name
            case .productNameLike(let text): return device.productName?.localizedCaseInsensitiveContains(text) == true
            case .vendor(let value): return device.hardware.vendor == value
            case .model(let value): return device.hardware.product == value
            case .serial(let value): return device.hardware.serial == value
            case .script(let selector):
                return screen.uuid.caseInsensitiveCompare(selector) == .orderedSame || selector == String(screen.id)
            }
        }
        guard !matches.isEmpty else { throw HardwareError.noDevice }
        return matches
    }

    @MainActor
    func select(_ screens: [DisplayInfo], requireUnique: Bool = false) throws -> [DisplayInfo] {
        let matches = try matching(screens.map(CommandDisplay.init))
        if requireUnique && matches.count != 1 { throw HardwareError.ambiguous }
        return matches.compactMap(\.desktop)
    }
}

enum DisplayWrite: Equatable {
    case mode(ModeCommand)
    case adjustment(DisplayAdjustment)
    case level(DDCFeature, Double), offset(DDCFeature, Double)
    case mute(Bool), autoBrightness(Bool)
    case input(UInt16)

    init?(_ fields: [(String, String?)], scale: DisplayLevel) {
        if scale.isDefault, let mode = ModeCommand(fields) {
            self = .mode(mode)
            return
        }
        guard fields.count == 1, let (key, value) = fields.first, let text = value else { return nil }
        if let feature = DisplayProperty.levels[key] {
            guard let ratio = scale.normalized(text) else { return nil }
            self = scale.offset ? .offset(feature, ratio) : .level(feature, ratio)
            return
        }
        if key == "rotation", scale.allowsAngle, let angle = Int32(text),
           DisplayAdjustment.valid(angle, offset: scale.offset) {
            self = .adjustment(.rotation(angle, offset: scale.offset))
            return
        }
        guard scale.isDefault else { return nil }
        switch key {
        case "hdr" where text == "on" || text == "off":
            self = .adjustment(.hdr(text == "on"))
        case "mute", "autobrightness":
            guard text == "on" || text == "off" else { return nil }
            self = key == "mute" ? .mute(text == "on") : .autoBrightness(text == "on")
        case "changeinputsource", "input":
            guard let code = UInt16(text), (1...255).contains(code) else { return nil }
            self = .input(code)
        default: return nil
        }
    }

    var verifiesResult: Bool {
        switch self {
        case .mode, .adjustment: true
        default: false
        }
    }

    var successText: String { verifiesResult ? #"{"confirmed":true}"# : #"{"submitted":true}"# }

    @MainActor func submit(to screen: DisplayInfo) async throws {
        guard DisplayCatalog.identity(screen.id) == screen.uuid else { throw HardwareError.noDevice }
        switch self {
        case .mode(let mode): try mode.apply(to: screen)
        case .adjustment(let change): _ = try await DisplayTrial.shared.automate(change, on: screen)
        case .autoBrightness(let value): try await DisplayHardware.setAutoBrightness(value, for: screen.id)
        case .mute(let value): try await DisplayHardware.setMuted(value, for: screen.id)
        case .input(let code): try await DisplayHardware.selectInput(code, for: screen.id, expectedUUID: screen.uuid)
        case .level(let feature, let fraction):
            try await DisplayHardware.setLevel(fraction, feature: feature, for: screen.id)
        case .offset(let feature, let delta):
            let current = try await DisplayLevel.current(feature, for: screen.id)
            let next = DisplayLevel.applying(delta, to: current)
            guard next != current else { return }
            guard DisplayCatalog.identity(screen.id) == screen.uuid else { throw HardwareError.noDevice }
            try await DisplayHardware.setLevel(next, feature: feature, for: screen.id)
        }
    }
}

struct DisplayRequest: Equatable {
    let target: DisplayTarget
    let properties: [DisplayProperty]
    let write: DisplayWrite?
    private(set) var scale = DisplayLevel()

    init?(reading keys: [String], from target: DisplayTarget) {
        let properties = keys.compactMap { DisplayProperty(key: $0.lowercased()) }
        guard !keys.isEmpty, properties.count == keys.count else { return nil }
        self.target = target
        self.properties = properties
        write = nil
    }

    init?(_ args: [String], onFields: ([(String, String?)]) -> Void = { _ in }) {
        guard let operation = args.first, operation == "get" || operation == "set" else { return nil }
        var selectors = [DisplayTarget]()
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
            case ("type", let type?), ("devicetype", let type?):
                switch type.lowercased() {
                case "display": choice = .virtual(false)
                case "virtualscreen": choice = .virtual(true)
                default: return nil
                }
            case ("objecttype", let type?) where type.lowercased() == "display": choice = .all
            case ("builtin", let text?) where text == "on" || text == "off": choice = .builtIn(text == "on")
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
            case ("productname", let text?), ("productnamelike", let text?):
                guard operation == "get", !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                choice = key == "productname" ? .productName(text) : .productNameLike(text)
            case ("value", let text?) where operation == "set":
                guard explicitValue == nil else { return nil }
                explicitValue = text
                continue
            case ("min", _), ("max", _), ("offset", _), ("value", nil):
                guard scale.accept(key, value: value, writing: operation == "set") else { return nil }
                continue
            case ("vcp", let text?) where operation == "get":
                guard vcp == nil, let code = DisplayProperty.vcpCode(text) else { return nil }
                vcp = code
                continue
            default:
                fields.append((key, value))
                continue
            }
            selectors.append(choice)
        }

        let target = selectors.count > 1 ? DisplayTarget.intersection(selectors) : selectors.first
        guard scale.valid else { return nil }
        if operation == "set" {
            if let explicitValue {
                guard fields.count == 1, fields[0].1 == nil else { return nil }
                fields[0].1 = explicitValue
            }
            guard let target, let write = DisplayWrite(fields, scale: scale) else { return nil }
            self.target = target
            self.properties = []
            self.write = write
            onFields(fields)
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
        if !scale.isDefault {
            for property in properties {
                guard case .level = property else { return nil }
            }
        }
        self.target = target ?? (properties == [.identifiers] ? .all : .main)
        self.properties = properties
        self.write = nil
        onFields(fields)
    }

    // 写入后主屏可能改变。读回时仍需按原编号与 UUID 从全部桌面定位。
    var catalogQuery: DisplayCatalog.Query {
        let includeModes: Bool
        if case let .mode(command) = write {
            includeModes = command.number != nil
        } else {
            includeModes = properties.contains(.modes) || properties.contains(.rates) || properties.contains(.modeNumber)
        }
        return .init(includeModes: includeModes, mainOnly: write == nil && target == .main,
                     inspectModes: properties.contains(.colorDepth))
    }

    @MainActor
    func execute() async throws -> String {
        let desktops = DisplayCatalog.screens(catalogQuery)
        if let write {
            let screens = try target.select(desktops, requireUnique: true)
            try await write.submit(to: screens[0])
            return write.successText
        }
        let panel = target.needsPanel ? AdvancedDisplayAPI.missingBuiltIn(among: desktops) : nil
        return try await read(desktops: desktops, panel: panel)
    }

    @MainActor
    func read(desktops: [DisplayInfo], panel: BuiltInRecovery?) async throws -> String {
        var devices = desktops.map(CommandDisplay.init)
        if let panel { devices.append(CommandDisplay(panel)) }
        var output = [String]()
        for device in try target.matching(devices) {
            for property in properties { output.append(try await property.read(device, scale: scale)) }
        }
        return output.joined(separator: ",")
    }
}
