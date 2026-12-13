/**
 * [INPUT]: 从 DisplayRequest 识别只需主屏当前模式或可用模式的属性。另行分派 JSON、缩放、合盖、色彩与 MCP。
 * [OUTPUT]: 主屏文本查询按需读取一次模式列表，跳过窗口枚举。提供独立的主屏 JSON 快照。帮助列出渲染位深查询与模式编号切换。导出保留原始 XML。JSON 命令将错误写入结构化响应，普通命令仍使用标准错误。
 * [POS]: 无窗口入口。带额外条件的主屏请求仍交给桌面枚举。MCP 只使用 DisplayQuery。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation
import CoreGraphics

enum CommandAction: Equatable {
    case help, server, installedProfiles
    case mainMode([DisplayProperty.ModeMetric])
    case mainModeList([DisplayProperty])
    case read(DisplayQuery, String?)
    case write(String, DDCFeature, UInt16)
    case request(DisplayRequest)
    case systemColor(SystemColorCommand)
    case lid(LidCommand)
    case scaling(DisplayTarget, String?)

    init?(_ args: [String]) {
        let operation = args.first == "--cli" ? Array(args.dropFirst()) : args
        if args == ["--help"] || args == ["help"] || args == ["--cli", "--help"] || args == ["--cli"] {
            self = .help
        } else if args == ["--cli", "resolution"] {
            self = .mainMode([.resolution])
        } else if args == ["--mcp"] {
            self = .server
        } else if args == ["--cli", "lid"] {
            self = .lid(.report)
        } else if args.starts(with: ["--cli", "scaling"]) {
            guard (3...4).contains(args.count),
                  args.dropFirst(2).allSatisfy({ !$0.isEmpty && !$0.hasPrefix("-") }) else { return nil }
            self = .scaling(args[2] == "main" ? .main : .script(args[2]), args.count == 4 ? args[3] : nil)
        } else if let query = LidCommand(operation) {
            self = .lid(query)
        } else if operation.count == 2, operation[0] == "get",
                  ["-installedcolorprofileurls", "--installedcolorprofileurls"].contains(operation[1].lowercased()) {
            self = .installedProfiles
        } else if args.first == "--cli", args.count >= 2, let query = DisplayQuery(rawValue: args[1]),
                  args.count == (query.requiresSelector ? 3 : 2) {
            self = .read(query, args.dropFirst(2).first)
        } else if args.count == 5, args[0] == "--cli", args[1] == "set", !args[2].isEmpty,
                  let value = UInt16(args[4]) {
            let feature: DDCFeature
            switch args[3] {
            case "brightness": feature = .brightness
            case "contrast": feature = .contrast
            case "volume": feature = .volume
            case "input": feature = .input
            default: return nil
            }
            guard feature == .input ? (1...255).contains(value) : value <= 100 else { return nil }
            self = .write(args[2], feature, value)
        } else if args.count >= 4, args[0] == "--cli", args[1] == "read" {
            let target: DisplayTarget = args[2] == "main" ? .main : .script(args[2])
            guard let request = DisplayRequest(reading: Array(args.dropFirst(3)), from: target) else { return nil }
            self = Self.route(request)
        } else if let global = SystemColorCommand(operation) {
            self = .systemColor(global)
        } else if let request = DisplayRequest(operation) {
            self = Self.route(request)
        } else {
            return nil
        }
    }

    // MARK: - 完整解析后再选择读取方式。不能丢弃组合筛选条件或混合查询中的其他属性。
    private static func route(_ request: DisplayRequest) -> Self {
        guard request.target == .main, request.write == nil else { return .request(request) }
        var metrics = [DisplayProperty.ModeMetric]()
        for property in request.properties {
            switch property {
            case .mode(let metric): metrics.append(metric)
            case .modeNumber, .modes, .rates: continue
            default: return .request(request)
            }
        }
        return metrics.count == request.properties.count ? .mainMode(metrics) : .mainModeList(request.properties)
    }
}

@MainActor
enum DisplayCommand {
    static let help = """
    MacBento — 用法 / Usage
      --cli resolution                            主屏逻辑分辨率 / Main display resolution
      --cli list                                  列出显示器 / List displays
      --cli main-mode                             主屏当前模式 / Main mode snapshot (JSON)
      json -request='{"commands":["get"],"parameters":{"displayWithMainStatus":null,"resolution":null}}'
      get [TARGET] -resolution -json              结构化结果 / Structured response
      --cli lid                                   合盖诊断 JSON / Lid diagnostic JSON
      get -lidAngle -lidClosed                    铰链角度和合盖状态 / Hinge degrees and lid state
      get -builtIn=on -asleep                     在线内屏的睡眠状态 / Online built-in display sleep state
      --cli modes DISPLAY                         显示模式 / List modes
      --cli scaling DISPLAY                       缩放目标 JSON / Scaling target JSON
      --cli scaling DISPLAY PLAN.json             只输出 XML，不安装 / Export XML to stdout only
      --cli hardware DISPLAY                      硬件读数 / Read hardware controls
      --cli edid DISPLAY                          识别数据 / Read EDID (Base64)
      --cli read DISPLAY KEY [KEY ...]            按顺序读取属性 / Read properties in order
      --cli set DISPLAY brightness|contrast|volume 0..100
      --cli set DISPLAY input 1..255
      get [TARGET] -resolution -hiDPI -refreshRate
      get [TARGET] -colorDepth                   每通道渲染位数 / Rendered bits per channel
      get [TARGET] -displayModeList | -displayModeNumber | -refreshRateList
      set TARGET -displayModeNumber=N            按本次列表编号切换 / Select a current list index
      set TARGET -resolution=1920x1080 -hiDPI=on -refreshRate=60Hz
      get [TARGET] -hdr -rotation -identifier=name
      get [TARGET] -placement -main -mirror       位置、主屏与镜像组 / Placement, main and mirror status
      get [TARGET] -identifier=productName       显示器产品名称 / Display product name
      get -productName=NAME -name                按产品名选屏 / Exact product name
      get -productNameLike=TEXT -name            按部分产品名选屏 / Partial product name
      get [TARGET] -edrHeadroom -potentialEDRHeadroom
      get [TARGET] -colorProfileURL | -xdrPreset | -xdrPresetList
      get -installedColorProfileURLs
      get [TARGET] -hardwareBrightness -volume -hardwareContrast
      get [TARGET] -hardwareBrightness -min=0 -max=100
      get [TARGET] -hardwareBrightness -value -min -max
      set TARGET -offset -hardwareBrightness=-10%
      get [TARGET] -autoBrightness | -brightnessNits | -ambientLight | -appleBrightnessReport
      set TARGET -autoBrightness=on
      get -nightShift -nightShiftValue -trueTone
      set -nightShift=on | -nightShiftValue=50% | -trueTone=off
      toggle -nightShift | -trueTone
      get [TARGET] -osEDID | -i2cEDID | -EDIDReport | -ddc -vcp=0x10
      get -identifiers                            设备身份，含离线内建屏 / Identities including an offline panel
      get -displayWithMouse -name -connected
      set TARGET -hdr=on|off | -rotation=0|90|180|270 | -offset -rotation=-90
      set TARGET -brightness=0.8 | -volume=25% | -mute=on
      TARGET = -displayWithMainStatus | -displayID=ID | -UUID=UUID | -name=NAME
             | -nameLike=TEXT | -displayWithMouse | -vendor=ID | -model=ID | -serial=ID
             | -type=Display|VirtualScreen | -builtIn=on|off
      --mcp                                       只读工具 / Read-only tools (stdio)
      --help                                      帮助 / Help

    DISPLAY 使用 list 返回的编号或 UUID。Use an ID or UUID from list.
    read 和 scaling 另支持 main。get 默认选主屏。set 必须指定唯一目标。
    read and scaling accept main. get defaults to the main screen. set requires a unique target.
    组合条件取交集。偏移量使用所选量程。
    Selectors intersect. Offset values use the chosen range.
    输入源使用十进制 DDC 编号。切换会中断画面。
    Use a decimal DDC input code. Changing inputs can interrupt the picture.
    显示模式可单独或组合设置。未指定项保持当前值。只接受固定刷新率。
    Combine mode options or set one. Omitted values stay unchanged. Fixed rates only.
    模式、HDR 和旋转写入后自动核对。其他硬件指令请重新读取确认。
    Modes, HDR and rotation check readback. Read other hardware controls separately.
    """

    static func readMainMode(_ metrics: [DisplayProperty.ModeMetric], current: () -> DisplayMode?) throws -> String {
        guard let mode = current() else { throw HardwareError.noDevice }
        return metrics.map { $0.value(mode) }.joined(separator: ",")
    }

    static func readMainModeList(_ fields: [DisplayProperty], current: DisplayMode,
                                 available: () -> [DisplayMode]) throws -> String {
        let modes = DisplayCatalog.orderedModes(available(), current: current)
        return try fields.map { try $0.listing(current: current, modes: modes) }.joined(separator: ",")
    }

    static func run(_ arguments: [String]) async -> Int32 {
        if JSONCommand.handles(arguments) {
            let reply = await JSONCommand.respond(arguments)
            print(String(decoding: reply.data, as: UTF8.self))
            return reply.success ? 0 : (reply.issue == nil ? 1 : 2)
        }
        guard let action = CommandAction(arguments) else {
            let reason = "命令不受支持或参数无效。Unsupported command or invalid arguments.\n"
            FileHandle.standardError.write(Data((reason + help + "\n").utf8))
            return 2
        }
        do {
            switch action {
            case .mainMode(let metrics):
                let output = try readMainMode(metrics) {
                    CGDisplayCopyDisplayMode(CGMainDisplayID()).map(DisplayMode.init)
                }
                print(output)
            case .mainModeList(let fields):
                let id = CGMainDisplayID()
                guard let source = CGDisplayCopyDisplayMode(id),
                      let uuid = DisplayCatalog.identity(id) else { throw HardwareError.noDevice }
                let current = DisplayMode(source)
                let output = try readMainModeList(fields, current: current) {
                    DisplayCatalog.available(id).map(DisplayMode.init)
                }
                guard CGMainDisplayID() == id, DisplayCatalog.identity(id) == uuid,
                      CGDisplayCopyDisplayMode(id).map(DisplayMode.init) == current else { throw ModeCommand.Failure.changed }
                print(output)
            case .installedProfiles:
                print(DisplayProfile.installed().map { $0.id.absoluteString }.joined(separator: "\n"))
            case .help:
                print(help)
            case .server:
                try await DisplayMCP().serve()
            case .lid(let query):
                print(try query.output(LidReading.read()))
            case .scaling(let target, let path):
                let data = try ScalingCommand.execute(target, path: path)
                try FileHandle.standardOutput.write(contentsOf: data)
            case .systemColor(let command):
                print(try await command.execute())
            case .request(let request):
                print(try await request.execute())
            case .read(let query, let selector):
                let data = try await query.read(selector)
                print(String(decoding: data, as: UTF8.self))
            case .write(let selector, let feature, let value):
                let screen = try DisplayQuery.resolve(selector, in: DisplayCatalog.screens(includeModes: false))
                let write = feature == .input ? DisplayWrite.input(value) : .level(feature, Double(value) / 100)
                try await write.submit(to: screen)
                print(#"{"submitted":true}"#)
            }
            return 0
        } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            return 1
        }
    }
}
