/**
 * [INPUT]: ScalingTarget 核对唯一桌面的型号与模式。ScalingInstallation 提供磁盘状态。可选 JSON 指定草稿。像素步长与放大率间隔只接受其一。
 * [OUTPUT]: ScalingCommand 返回目标和 ScalingAudit 的逐项核验结果，指定草稿时只导出 XML。
 * [POS]: 命令行与缩放预览共用编码器。文件输入仅限本地脚本，不向 MCP 开放，不安装覆盖文件。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

enum ScalingCommand {
    @MainActor
    static func execute(_ selector: DisplayTarget, path: String?) throws -> Data {
        let screens = DisplayCatalog.screens(includeModes: false)
        let display = try selector.select(screens, requireUnique: true)[0]
        guard let (target, modes) = ScalingTarget.snapshot(display, screens: screens) else { throw Issue.unavailable }
        guard let path else {
            return try report(target, display: display, state: ScalingInstallation(model: target.model).read(),
                              modes: modes)
        }
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        return try export(data, for: target)
    }

    static func report(_ target: ScalingTarget, display: DisplayInfo, state: ScalingInstallation.State,
                       modes: [DisplayMode]) throws -> Data {
        let native = target.native.map { "\($0.width)x\($0.height)" }
        var fields: [String: Any] = [
            "displayID": display.id, "name": display.name,
            "vendor": target.model.vendor, "product": target.model.product,
            "native": native as Any, "rotated": target.rotated,
            "matchingNames": target.matchingNames, "installPath": target.model.installURL.path
        ]
        if state.installed, let audit = ScalingAudit(model: target.model, state: state,
                                                     modes: modes, rotated: target.rotated) {
            fields["installation"] = "managed"
            let sizes: [[String: Any]] = audit.rows.map {
                ["width": $0.size.width, "height": $0.size.height,
                 "hiDPI": $0.high as Any, "standard": $0.standard as Any]
            }
            fields["availability"] = [
                "hiDPI": audit.highCount, "standard": audit.standardCount,
                "missing": audit.missingCount, "unknown": audit.unknownCount,
                "readOnly": audit.readOnly, "sizes": sizes
            ] as [String: Any]
        } else {
            fields["installation"] = state == .absent ? "absent" : "conflict"
        }
        var data = try JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys, .withoutEscapingSlashes])
        data.append(0x0A)
        return data
    }

    static func export(_ data: Data, for target: ScalingTarget) throws -> Data {
        let file: PlanFile
        do {
            file = try JSONDecoder().decode(PlanFile.self, from: data)
        } catch is DecodingError {
            throw Issue.invalidJSON
        }
        return try file.plan.prepare(for: target.model, native: target.native).data
    }

    private enum Issue: String, LocalizedError {
        case unavailable = "无法核实直连屏的型号和连接状态。Cannot verify a directly connected display."
        case invalidJSON = "请检查方案的 JSON 格式和字段类型。Check the plan JSON and field types."
        case unknownField = "方案包含未知字段。Unknown field in the scaling plan."
        case invalidSize = "请按 1920x1080 格式填写正整数尺寸。Use positive dimensions such as 1920x1080."
        case multipleSteps = "请选择宽度步长或放大率间隔。Choose either step or magnificationStep."
        case inactiveRange = "面板、边界和步长需要启用灵活缩放。Set flexible to true for panel, bounds or step."

        var errorDescription: String? { rawValue }
    }

    // MARK: - 脚本只填尺寸。逐项解析可拒绝拼错的字段，避免静默导出错误的配置。
    private struct PlanFile: Decodable {
        private struct Field: CodingKey {
            let stringValue: String
            var intValue: Int? { nil }
            init(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { return nil }
        }

        let plan: ScalingPlan

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: Field.self)
            var result = ScalingPlan()
            for key in fields.allKeys {
                switch key.stringValue {
                case "flexible": result.flexible = try fields.decode(Bool.self, forKey: key)
                case "panel": result.panel = try Self.row(fields.decode(String.self, forKey: key))
                case "minimum": result.minimum = try Self.row(fields.decode(String.self, forKey: key))
                case "maximum": result.maximum = try Self.row(fields.decode(String.self, forKey: key))
                case "step": result.step = try fields.decode(Int.self, forKey: key)
                case "magnificationStep": result.magnificationStep = try fields.decode(Int.self, forKey: key)
                case "custom": result.custom = try fields.decode([String].self, forKey: key).map(Self.row)
                case "includeStandard": result.includeStandard = try fields.decode(Bool.self, forKey: key)
                case "name": result.name = try fields.decode(String.self, forKey: key)
                default: throw Issue.unknownField
                }
            }
            let keys = Set(fields.allKeys.map(\.stringValue))
            if result.magnificationStep != nil && keys.contains("step") { throw Issue.multipleSteps }
            if !result.flexible && !keys.isDisjoint(with: ["panel", "minimum", "maximum", "step", "magnificationStep"]) {
                throw Issue.inactiveRange
            }
            plan = result
        }

        private static func row(_ text: String) throws -> ScalingPlan.Row {
            guard let size = ModeCommand.Size(text) else { throw Issue.invalidSize }
            let row = ScalingPlan.Row(width: String(size.width), height: String(size.height))
            guard row.size != nil else { throw ScalingPlan.Issue.overflow }
            return row
        }
    }
}
