/**
 * [INPUT]: 读取 AppKit 当前桌面和 CoreGraphics 在线状态、完整模式列表。
 * [OUTPUT]: DisplayInfo 按需生成模式、渲染报告与缩放基准快照。列表和命令共用唯一模式顺序和同尺寸刷新率筛选。DisplayCatalog 可在读取模式和桌面名称前跳过副屏。
 * [POS]: 隔离易变的显示编号。收藏用系统 UUID 保存，切换前再次核对身份。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit

struct DisplayInfo: Identifiable, Codable {
    let id: CGDirectDisplayID
    let uuid, name: String
    let builtIn, primary: Bool
    let current: DisplayMode
    let modes: [DisplayMode]
    let choices: [DisplayMode]
    let scaleReference: ScaleReference?
    let inspections: [DisplayMode: ModeInspection]?

    init(id: CGDirectDisplayID, uuid: String, name: String, builtIn: Bool, primary: Bool,
         current: DisplayMode, modes: [DisplayMode], scaleReference: ScaleReference? = nil,
         inspections: [DisplayMode: ModeInspection]? = nil) {
        self.id = id
        self.uuid = uuid
        self.name = name
        self.builtIn = builtIn
        self.primary = primary
        self.current = current
        self.modes = modes
        self.scaleReference = scaleReference
        self.inspections = inspections
        self.choices = DisplayMode.choices(modes, near: current)
    }

    // 缩放滑块和快捷键仅移动到相同比例的桌面。下拉菜单保留全部模式。
    var scaleSteps: [DisplayMode] {
        choices.filter { $0.isScaleStep(from: current) }
    }

    var rates: [DisplayMode] { Self.rates(in: modes, at: current) }

    static func rates(in modes: [DisplayMode], at current: DisplayMode) -> [DisplayMode] {
        modes.filter { $0.sameScale(as: current) }.sorted { $0.milliHz > $1.milliHz }
    }
    var symbol: String { builtIn ? "laptopcomputer" : "display" }
    var favoriteKey: String { "favorites." + uuid }
}

enum DisplayCatalog {
    // 失效编号返回全 1 位，Intel 上是无符号数。只有 1 表示在线。
    static func isOnline(_ id: CGDirectDisplayID) -> Bool { CGDisplayIsOnline(id) == 1 }

    static func identity(_ id: CGDirectDisplayID) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }

    static func available(_ id: CGDirectDisplayID) -> [CGDisplayMode] {
        let options = [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary
        return (CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode] ?? [])
            .filter { $0.isUsableForDesktopGUI() }
    }

    // MARK: - 模式列表与写入前复核使用同一排序。当前模式也占一个位置。
    static func orderedModes(_ modes: [DisplayMode], current: DisplayMode) -> [DisplayMode] {
        var unique = Set(modes)
        unique.insert(current)
        return unique.sorted {
            ($0.width, $0.height, $0.pixelWidth, $0.pixelHeight, $0.milliHz) <
            ($1.width, $1.height, $1.pixelWidth, $1.pixelHeight, $1.milliHz)
        }
    }

    @MainActor static func screens(includeModes: Bool = true) -> [DisplayInfo] {
        screens(Query(includeModes: includeModes, mainOnly: false))
    }

    struct Query {
        let includeModes: Bool
        let mainOnly: Bool
        var inspectModes = false
    }

    @MainActor static func screens(_ query: Query) -> [DisplayInfo] {
        let primary = CGMainDisplayID()
        return NSScreen.screens.compactMap { screen in
            guard let id = screen.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID,
                  !query.mainOnly || id == primary,
                  let uuid = identity(id), let native = CGDisplayCopyDisplayMode(id) else { return nil }
            let current = DisplayMode(native)
            var reference = ScaleReference()
            // MARK: - 只查位深时无需枚举。组合查询复用已读取的模式，重复档位合并冲突报告。
            var reports = [DisplayMode: ModeInspection]()
            if query.inspectModes { reports[current] = ModeInspection(native) }
            let modes = query.includeModes ? orderedModes(available(id).map { source in
                let mode = DisplayMode(source)
                reference.record(mode, flags: source.ioFlags)
                if query.inspectModes {
                    let report = ModeInspection(source)
                    if reports[mode] == nil { reports[mode] = report }
                    else { reports[mode]?.merge(report) }
                }
                return mode
            }, current: current) : [current]
            return DisplayInfo(id: id, uuid: uuid, name: screen.localizedName,
                               builtIn: CGDisplayIsBuiltin(id) != 0, primary: id == primary,
                               current: current, modes: modes, scaleReference: query.includeModes ? reference : nil,
                               inspections: query.inspectModes ? reports : nil)
        }
    }
}
