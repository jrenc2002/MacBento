/**
 * [INPUT]: CoreGraphics 直读主屏当前模式。其余查询在主线程通过 DisplayCatalog 枚举桌面，DisplayTarget 匹配编号或 UUID，DisplayHardware 异步读取硬件。
 * [OUTPUT]: DisplayQuery 按需输出无设备身份的主屏 JSON 快照、显示器、模式、硬件状态与 EDID。
 * [POS]: 命令行和 MCP 共用的只读边界。仅模式查询遍历分辨率列表。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation
import CoreGraphics

enum DisplayQuery: String, CaseIterable {
    case list, modes, hardware, edid, mainMode = "main-mode"

    var requiresSelector: Bool {
        switch self {
        case .list, .mainMode: false
        case .modes, .hardware, .edid: true
        }
    }

    // MARK: - 每次调用只读取当前模式。不缓存上次主屏，也不调用窗口列表。
    struct MainMode: Encodable {
        let mode: DisplayMode
        let hiDPI: Bool
        let colorDepth: Int?

        init(mode: DisplayMode, depth: Int?) {
            self.mode = mode
            hiDPI = mode.hiDPI
            colorDepth = depth
        }

        static func read() throws -> Self {
            let id = CGMainDisplayID()
            guard id != kCGNullDirectDisplay, let source = CGDisplayCopyDisplayMode(id),
                  CGMainDisplayID() == id else { throw HardwareError.noDevice }
            return Self(mode: DisplayMode(source), depth: ModeInspection(source).depth)
        }
    }

    @MainActor static func resolve(_ selector: String, in screens: [DisplayInfo]) throws -> DisplayInfo {
        try DisplayTarget.script(selector).select(screens, requireUnique: true)[0]
    }

    // MARK: - 缺失的控制项不输出，避免把未知误解为零。
    struct Levels: Encodable {
        let brightness, contrast, volume: Double?
        let input: UInt16?
        let muted: Bool?

        init(_ snapshot: HardwareSnapshot) {
            brightness = snapshot.brightness.map { $0 * 100 }
            contrast = snapshot.controls[.contrast]?.fraction.map { $0 * 100 }
            volume = snapshot.controls[.volume]?.fraction.map { $0 * 100 }
            input = snapshot.controls[.input]?.current
            muted = snapshot.controls[.mute].map { $0.current == 1 }
        }
    }

    private struct Summary: Encodable {
        let id: UInt32
        let uuid, name: String
        let builtIn, primary: Bool
        let current: DisplayMode

        init(_ screen: DisplayInfo) {
            id = screen.id
            uuid = screen.uuid
            name = screen.name
            builtIn = screen.builtIn
            primary = screen.primary
            current = screen.current
        }
    }

    @MainActor
    func read(_ selector: String?) async throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        func selected() throws -> DisplayInfo {
            try Self.resolve(selector ?? "", in: DisplayCatalog.screens(includeModes: self == .modes))
        }
        switch self {
        case .mainMode:
            return try encoder.encode(MainMode.read())
        case .list:
            return try encoder.encode(DisplayCatalog.screens(includeModes: false).map(Summary.init))
        case .modes:
            return try encoder.encode(selected().modes)
        case .hardware:
            let screen = try selected()
            return try await encoder.encode(Levels(DisplayHardware.snapshot(for: screen.id)))
        case .edid:
            let screen = try selected()
            let data = try await DisplayHardware.edid(for: screen.id)
            return try encoder.encode(["base64": data.base64EncodedString()])
        }
    }
}
