/**
 * [INPUT]: 命令行给出列表编号或部分模式条件，快捷指令给出包含渲染像素的完整模式。DisplayCatalog 枚举实际选项。
 * [OUTPUT]: ModeCommand 按编号时先复核排序，核对模式与设备身份后切换。读回不符时恢复旧模式。成功后仅更新已启用的保护项。
 * [POS]: 两个自动化入口共用匹配、提交和还原路径。离线测试只注入读写闭包。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics
import Foundation

struct ModeCommand: Equatable {
    struct Size: Equatable {
        let width: Int
        let height: Int

        init?(_ text: String) {
            let parts = text.lowercased().split(separator: "x", omittingEmptySubsequences: false)
            guard parts.count == 2, let width = UInt32(parts[0]), let height = UInt32(parts[1]),
                  width > 0, height > 0 else { return nil }
            self.width = Int(width)
            self.height = Int(height)
        }
    }

    private(set) var size: Size?
    private(set) var hiDPI: Bool?
    private(set) var milliHz: Int?
    private(set) var number: Int?
    private var exact: DisplayMode?

    init(exact: DisplayMode) { self.exact = exact }

    init?(_ fields: [(String, String?)]) {
        guard !fields.isEmpty else { return nil }
        for (key, text) in fields {
            guard let text else { return nil }
            switch key {
            case "displaymodenumber" where fields.count == 1:
                guard !text.isEmpty, text.utf8.allSatisfy({ (48...57).contains($0) }),
                      let index = UInt32(text) else { return nil }
                number = Int(index)
            case "resolution" where size == nil:
                guard let parsed = Size(text) else { return nil }
                size = parsed
            case "hidpi" where hiDPI == nil:
                guard ["on", "off"].contains(text.lowercased()) else { return nil }
                hiDPI = text.lowercased() == "on"
            case "refreshrate" where milliHz == nil:
                guard let rate = Self.fixedRate(text) else { return nil }
                milliHz = rate
            default: return nil
            }
        }
    }

    // MARK: - 使用整数毫赫兹，不把 59.94 Hz、60 Hz 或可变刷新率混为一项。
    private static func fixedRate(_ text: String) -> Int? {
        var value = text.lowercased().trimmingCharacters(in: .whitespaces)
        if value.hasSuffix("hz") { value = value.dropLast(2).trimmingCharacters(in: .whitespaces) }
        let parts = value.split(omittingEmptySubsequences: false) { $0 == "." || $0 == "," }
        guard (1...2).contains(parts.count),
              parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } }),
              let hertz = UInt32(parts[0]) else { return nil }
        let decimal = parts.count == 2 ? String(parts[1]) : ""
        guard decimal.count <= 3, let fraction = Int((decimal + "000").prefix(3)) else { return nil }
        let rate = Int(hertz) * 1000 + fraction
        return rate > 0 ? rate : nil
    }

    // MARK: - 省略条件沿用当前值。刷新率单独变化时还要保留实际渲染尺寸。
    func select(current: DisplayMode, available: [DisplayMode]) throws -> DisplayMode {
        if let number {
            let ordered = DisplayCatalog.orderedModes(available, current: current)
            guard ordered.indices.contains(number) else { throw Failure.unavailable }
            return ordered[number]
        }
        if let exact {
            guard exact == current || available.contains(exact) else { throw Failure.unavailable }
            return exact
        }
        let width = size?.width ?? current.width
        let height = size?.height ?? current.height
        let density = hiDPI ?? current.hiDPI
        let rate = milliHz ?? current.milliHz
        let sameSize = width == current.width && height == current.height && density == current.hiDPI
        if sameSize && rate == current.milliHz { return current }
        let matches = Set(available.filter {
            $0.width == width && $0.height == height && $0.hiDPI == density && $0.milliHz == rate &&
            (!sameSize || $0.sameScale(as: current))
        })
        guard let selected = matches.first, matches.count == 1 else { throw Failure.unavailable }
        return selected
    }

    enum Failure: String, LocalizedError {
        case unavailable = "无法唯一匹配。请用 get -displayModeList 检查模式。No unique matching display mode."
        case changed = "目标或当前模式已改变。Display identity or current mode changed."
        case restored = "未能切换，已核实仍使用原模式。Mode change failed. Original mode verified."
        case restoreFailed = "无法确认已恢复原模式。请检查系统显示器设置。Could not verify rollback."

        var errorDescription: String? { rawValue }
    }

    // MARK: - 保留原生模式对象。即使切换后列表变化，仍可用原对象尝试恢复。
    func apply(to screen: DisplayInfo) throws {
        let id = screen.id
        guard let original = CGDisplayCopyDisplayMode(id), DisplayMode(original) == screen.current else {
            throw Failure.changed
        }
        let modes = DisplayCatalog.available(id)
        let selected = try apply(to: screen, available: modes.map(DisplayMode.init), matches: {
            DisplayCatalog.isOnline(id) && DisplayCatalog.identity(id) == screen.uuid
        }, read: {
            CGDisplayCopyDisplayMode(id).map(DisplayMode.init)
        }, write: { value in
            let mode = value == screen.current ? original : modes.first { DisplayMode($0) == value }
            guard let mode else { return false }
            return CGDisplaySetDisplayMode(id, mode, nil) == .success
        })
        ModePreferences(defaults: .standard).accept(selected, for: screen.uuid)
    }

    @discardableResult
    func apply(to screen: DisplayInfo, available: [DisplayMode], matches: () -> Bool,
               read: () -> DisplayMode?, write: (DisplayMode) -> Bool) throws -> DisplayMode {
        let original = screen.current
        let selected = try select(current: original, available: available)
        if let number {
            guard screen.modes.indices.contains(number), screen.modes[number] == selected else { throw Failure.changed }
        }
        guard read() == original, matches() else { throw Failure.changed }
        guard selected != original else { return selected }
        let accepted = write(selected)
        let actual = read()
        guard matches() else { throw Failure.changed }
        if accepted && actual == selected { return selected }
        // 系统接受切换后，旧读数仍可短暂保留。重发原模式以覆盖待生效的设置。
        if accepted || actual != original {
            let reverted = write(original)
            let restored = read()
            guard reverted, matches(), restored == original else { throw Failure.restoreFailed }
        }
        throw Failure.restored
    }
}
