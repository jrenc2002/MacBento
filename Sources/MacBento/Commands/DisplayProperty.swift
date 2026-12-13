/**
 * [INPUT]: CommandDisplay 校验产品名、镜像和坐标。DisplayMode 提供模式，ModeInspection 提供已核对的渲染位深，NSScreen 提供动态余量。
 * [OUTPUT]: 区分系统名称和产品名。主屏直读和完整桌面共用模式列表、编号与刷新率输出。按全局逻辑坐标输出位置。镜像表示加入镜像组。
 * [POS]: 主屏直读和桌面枚举共用 ModeMetric。缺失的坐标或镜像标志不能替换为原点或关闭。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics
import Foundation

enum DisplayProperty: Equatable {
    case mode(ModeMetric), rotation, hdr, edrHeadroom, potentialEDRHeadroom, main, connected, asleep, placement, mirror
    case name, productName, displayID, uuid, vendor, model, serial, identifiers, modes, modeNumber, rates
    case edid, osEDID, report, ddc(UInt8), capabilities, rawCapabilities, inputs
    case level(DDCFeature), mute, input, apple(AppleMetric)
    case colorDepth, colorProfileURL, preset, presetList

    // MARK: - 这些属性只需要一份当前模式，不依赖设备身份或可选模式列表。
    enum ModeMetric: String {
        case resolution, pixels = "pixelresolution", hiDPI = "hidpi", rate = "refreshrate"

        func value(_ mode: DisplayMode) -> String {
            switch self {
            case .resolution: return "\(mode.width)x\(mode.height)"
            case .pixels: return "\(mode.pixelWidth)x\(mode.pixelHeight)"
            case .hiDPI: return mode.hiDPI ? "on" : "off"
            case .rate: return DisplayProperty.rateLabel(mode)
            }
        }
    }

    enum AppleMetric: String {
        case auto = "autobrightness", nits = "brightnessnits", ambient = "ambientlight"
        case report = "applebrightnessreport"

        func value(_ report: AppleBrightnessReport) throws -> String {
            switch self {
            case .auto:
                if let enabled = report.autoBrightness { return enabled ? "on" : "off" }
            case .nits:
                if let nits = report.nits { return String(nits) }
            case .ambient:
                if let lux = report.ambientLux { return String(lux) }
            case .report:
                let encoder = JSONEncoder()
                encoder.outputFormatting = .sortedKeys
                return String(decoding: try encoder.encode(report), as: UTF8.self)
            }
            throw HardwareError.unsupported
        }
    }

    static let levels: [String: DDCFeature] = [
        "brightness": .brightness, "hardwarebrightness": .brightness, "hardwarecontrast": .contrast,
        "volume": .volume, "hardwarevolume": .volume,
        "redhardwaregain": .redGain, "greenhardwaregain": .greenGain, "bluehardwaregain": .blueGain,
        "redhardwareblacklevel": .redBlackLevel, "greenhardwareblacklevel": .greenBlackLevel,
        "bluehardwareblacklevel": .blueBlackLevel
    ]

    static func identifier(_ key: String) -> Self? {
        switch key.lowercased() {
        case "name", "originalname": .name
        case "productname": .productName
        case "displayid": .displayID
        case "uuid": .uuid
        case "vendor": .vendor
        case "model": .model
        case "serial": .serial
        default: nil
        }
    }

    static func vcpCode(_ text: String) -> UInt8? {
        let key = text.lowercased()
        if key.hasPrefix("0x") { return UInt8(key.dropFirst(2), radix: 16) }
        switch key {
        case "audiovolume": return DDCFeature.volume.rawValue
        case "audiomute": return DDCFeature.mute.rawValue
        case "inputsource": return DDCFeature.input.rawValue
        case "luminance": return DDCFeature.brightness.rawValue
        case "contrast": return DDCFeature.contrast.rawValue
        default: return UInt8(key) ?? levels[key]?.rawValue
        }
    }

    init?(key: String) {
        if let metric = ModeMetric(rawValue: key) { self = .mode(metric); return }
        if let metric = AppleMetric(rawValue: key) { self = .apple(metric); return }
        if let field = Self.identifier(key) { self = field; return }
        if let level = Self.levels[key] { self = .level(level); return }
        switch key {
        case "rotation": self = .rotation
        case "hdr": self = .hdr
        case "edrheadroom": self = .edrHeadroom
        case "potentialedrheadroom": self = .potentialEDRHeadroom
        case "colordepth": self = .colorDepth
        case "colorprofileurl": self = .colorProfileURL
        case "xdrpreset": self = .preset
        case "xdrpresetlist": self = .presetList
        case "main": self = .main
        case "mirror": self = .mirror
        case "connected": self = .connected
        case "asleep": self = .asleep
        case "placement": self = .placement
        case "identifiers", "displaylist": self = .identifiers
        case "displaymodelist": self = .modes
        case "displaymodenumber": self = .modeNumber
        case "refreshratelist": self = .rates
        case "edid", "i2cedid": self = .edid
        case "osedid": self = .osEDID
        case "edidreport": self = .report
        case "ddccapabilities": self = .capabilities
        case "ddccapabilitiesstring": self = .rawCapabilities
        case "inputsourcelist": self = .inputs
        case "mute": self = .mute
        case "input", "inputsource": self = .input
        default: return nil
        }
    }

    // MARK: - 对脚本固定小数点格式，不受用户区域格式影响。
    static func rateLabel(_ mode: DisplayMode) -> String {
        guard mode.milliHz > 0 else { return "auto" }
        let value = mode.milliHz.isMultiple(of: 1000)
            ? String(mode.milliHz / 1000) : String(Double(mode.milliHz) / 1000)
        return value + "Hz"
    }

    @MainActor
    func read(_ screen: DisplayInfo) async throws -> String {
        try await read(CommandDisplay(screen))
    }

    @MainActor
    func read(_ device: CommandDisplay, scale: DisplayLevel = .init()) async throws -> String {
        let screen = device.endpoint
        let id = screen.id
        // 身份与在线状态始终可查。桌面数据只能来自活动快照。
        switch self {
        case .apple(let metric): return try await metric.value(device.brightnessReport())
        case .connected: return DisplayCatalog.isOnline(id) ? "on" : "off"
        case .asleep, .mirror:
            guard let flag = self == .mirror ? device.mirrorFlag : device.sleepFlag else { throw HardwareError.noDevice }
            switch flag {
            case 1: return "on"
            case 0: return "off"
            default: throw HardwareError.unsupported
            }
        case .name: return screen.name
        case .displayID: return String(id)
        case .uuid: return screen.uuid
        case .vendor: return String(device.hardware.vendor)
        case .model: return String(device.hardware.product)
        case .serial: return String(device.hardware.serial)
        case .identifiers:
            let identity: [String: Any] = ["displayID": id, "UUID": screen.uuid, "name": screen.name,
                                           "vendor": device.hardware.vendor, "model": device.hardware.product,
                                           "serial": device.hardware.serial]
            let data = try JSONSerialization.data(withJSONObject: identity, options: .sortedKeys)
            return String(decoding: data, as: UTF8.self)
        default:
            guard let desktop = device.desktop else { throw HardwareError.noDevice }
            switch self {
            case .productName:
                guard let name = device.productName else { throw HardwareError.unsupported }
                return name
            case .osEDID:
                guard let bytes = device.systemEDID else { throw HardwareError.unsupported }
                return bytes.base64EncodedString()
            case .placement:
                guard let bounds = device.bounds else { throw HardwareError.noDevice }
                guard bounds.size.width > 0, bounds.size.height > 0,
                      bounds.width.isFinite, bounds.height.isFinite, !bounds.isInfinite,
                      let x = Int(exactly: bounds.origin.x), let y = Int(exactly: bounds.origin.y) else {
                    throw HardwareError.unsupported
                }
                return "\(x)x\(y)"
            case .level(let feature):
                let current = try await DisplayLevel.current(feature, for: id)
                return scale.isDefault ? String(current) : scale.output(fraction: current)
            case .preset, .presetList:
                return try presetText(device.references)
            default: return try await readActive(desktop)
            }
        }
    }

    func presetText(_ capabilities: AdvancedCapabilities) throws -> String {
        let modes = capabilities.referenceModes
        guard !modes.isEmpty else { throw HardwareError.unsupported }
        if self == .presetList { return modes.map { "\($0.id) - \($0.name)" }.joined(separator: "\n") }
        guard let current = modes.first(where: { $0.id == capabilities.selectedMode }) else {
            throw HardwareError.unsupported
        }
        return current.name
    }

    func listing(current: DisplayMode, modes: [DisplayMode]) throws -> String {
        switch self {
        case .mode(let metric): return metric.value(current)
        case .modeNumber:
            guard let index = modes.firstIndex(of: current) else { throw HardwareError.unsupported }
            return String(index)
        case .modes:
            return modes.enumerated().map { index, mode in
                let scale = mode.hiDPI ? " HiDPI" : ""
                return "\(index) - \(mode.width)x\(mode.height)\(scale) \(Self.rateLabel(mode))"
            }.joined(separator: "\n")
        case .rates: return DisplayInfo.rates(in: modes, at: current).map(Self.rateLabel).joined(separator: "\n")
        default: throw HardwareError.unsupported
        }
    }

    @MainActor
    private func readActive(_ screen: DisplayInfo) async throws -> String {
        let id = screen.id
        switch self {
        case .mode(let metric): return metric.value(screen.current)
        case .main: return screen.primary ? "on" : "off"
        case .colorDepth:
            guard let depth = screen.inspections?[screen.current]?.depth else { throw HardwareError.unsupported }
            return String(depth)
        case .colorProfileURL:
            guard let url = DisplayProfile.currentURL(id) else { throw HardwareError.unsupported }
            return url.absoluteString
        case .rotation: return String(Int(CGDisplayRotation(id).rounded()))
        case .edrHeadroom, .potentialEDRHeadroom:
            guard DisplayCatalog.isOnline(id), DisplayCatalog.identity(id) == screen.uuid,
                  let panel = AdvancedDisplayAPI.screen(id) else { throw HardwareError.noDevice }
            let value = self == .edrHeadroom ? panel.maximumExtendedDynamicRangeColorComponentValue
                : panel.maximumPotentialExtendedDynamicRangeColorComponentValue
            guard value.isFinite, value >= 1 else { throw HardwareError.unsupported }
            return String(Double(value))
        case .hdr:
            let endpoint = DisplayEndpoint(id: id, uuid: screen.uuid, name: screen.name)
            guard case .hdr(let value) = AdvancedDisplayAPI.current(.hdr(false), on: endpoint) else {
                throw HardwareError.unsupported
            }
            return value ? "on" : "off"
        case .modeNumber, .modes, .rates:
            return try listing(current: screen.current, modes: screen.modes)
        case .edid: return try await DisplayHardware.edid(for: id).base64EncodedString()
        case .report:
            let record = try await EDIDRecord(DisplayHardware.edid(for: id))
            return record.fields.map { $0 + "  " + $1 }.joined(separator: "\n") + "\n" + record.hexDump
        case .capabilities, .rawCapabilities, .inputs:
            let report = try await DisplayHardware.capabilities(for: id)
            if self == .rawCapabilities { return report.raw }
            if self == .inputs {
                return report.inputs.map { "\($0) - \(DDCInput.name($0))" }.joined(separator: "\n")
            }
            return report.codes.map { String(format: "0x%02X", $0) }.joined(separator: ",")
        case .ddc(let code): return try await String(DisplayHardware.readVCP(code, for: id).current)
        case .input, .mute:
            let code: DDCFeature = self == .input ? .input : .mute
            let value = try await DisplayHardware.readVCP(code.rawValue, for: id).current
            if self == .input, value > 0 { return String(value) }
            guard self == .mute, [1, 2].contains(value) else { throw HardwareError.unsupported }
            return value == 1 ? "on" : "off"
        default: throw HardwareError.unsupported
        }
    }
}
