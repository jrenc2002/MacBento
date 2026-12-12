/**
 * [INPUT]: 接收去掉可执行文件路径的参数，使用 DisplayQuery 和 DisplayHardware。
 * [OUTPUT]: DisplayCommand.run 写入标准输出并返回进程退出码。错误单独送到标准错误。
 * [POS]: 无窗口入口。仅命令行显式 set 可下发硬件设置，MCP 路径只使用查询。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation
import CoreGraphics

enum CommandAction: Equatable {
    case help, server, resolution
    case read(DisplayQuery, String?)
    case write(String, DDCFeature, UInt16)

    init?(_ args: [String]) {
        if args == ["--help"] || args == ["--cli", "--help"] || args == ["--cli"] {
            self = .help
        } else if args == ["--cli", "resolution"] || args == ["get", "-resolution"] {
            self = .resolution
        } else if args == ["--mcp"] {
            self = .server
        } else if args.first == "--cli", args.count >= 2, let query = DisplayQuery(rawValue: args[1]),
                  args.count == (query == .list ? 2 : 3) {
            self = .read(query, query == .list ? nil : args[2])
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
        } else {
            return nil
        }
    }
}

@MainActor
enum DisplayCommand {
    static let help = """
    OpenBetterDisplay — 用法 / Usage
      --cli resolution                            主屏逻辑分辨率 / Main display resolution
      --cli list                                  列出显示器 / List displays
      --cli modes DISPLAY                         显示模式 / List modes
      --cli hardware DISPLAY                      硬件读数 / Read hardware controls
      --cli edid DISPLAY                          识别数据 / Read EDID (Base64)
      --cli set DISPLAY brightness|contrast|volume 0..100
      --cli set DISPLAY input 1..255
      --mcp                                       只读工具 / Read-only tools (stdio)
      --help                                      帮助 / Help

    DISPLAY 使用 list 返回的编号或 UUID。Use an ID or UUID from list.
    输入源使用十进制 DDC 编号。切换会中断画面。
    Use a decimal DDC input code. Changing inputs can interrupt the picture.
    硬件写入返回指令发送状态。请重新读取以确认结果。
    Writes report submission. Read back the setting to verify the result.
    """

    static func run(_ arguments: [String]) async -> Int32 {
        guard let action = CommandAction(arguments) else {
            FileHandle.standardError.write(Data((help + "\n").utf8))
            return 2
        }
        do {
            switch action {
            case .resolution:
                guard let mode = CGDisplayCopyDisplayMode(CGMainDisplayID()) else { throw HardwareError.noDevice }
                print("\(mode.width)x\(mode.height)")
            case .help:
                print(help)
            case .server:
                try await DisplayMCP().serve()
            case .read(let query, let selector):
                let data = try await query.read(selector)
                print(String(decoding: data, as: UTF8.self))
            case .write(let selector, let feature, let value):
                let screen = try DisplayQuery.resolve(selector, in: DisplayCatalog.screens(includeModes: false))
                guard DisplayCatalog.identity(screen.id) == screen.uuid else { throw HardwareError.noDevice }
                if feature == .input {
                    try await DisplayHardware.selectInput(value, for: screen.id)
                } else {
                    try await DisplayHardware.setLevel(Double(value) / 100, feature: feature, for: screen.id)
                }
                print(#"{"submitted":true}"#)
            }
            return 0
        } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            return 1
        }
    }
}
