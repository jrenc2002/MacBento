/**
 * [INPUT]: 接收通过校验的设备、逐项结果和原始文本。系统读数与模式列表来自同一快照。
 * [OUTPUT]: JSONReply 汇总每项状态、数值模式编号、渲染位深、原生与默认标志，同时保留原命令输出及成功标志。
 * [POS]: JSON 命令的序列化边界，不再查询设备。失败项带原因，不把缺测当成零或关闭。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct JSONReply {
    typealias Object = [String: Any]
    var requestID: String?
    var issue: JSONInput.Issue?
    private(set) var entries = [Object]()
    private var values = [[String: String]]()
    private var payload = [String]()

    var success: Bool {
        issue == nil && !entries.isEmpty && entries.allSatisfy { $0["status"] as? String == "succeeded" }
    }

    var data: Data {
        let passed = entries.filter { $0["status"] as? String == "succeeded" }.count
        let skipped = entries.filter { $0["status"] as? String == "skipped" }.count
        let outcome = issue != nil ? "notRun" : (success ? "allSucceeded" :
            (passed > 0 ? "partiallySucceeded" : "noneSucceeded"))
        let malformed = issue == .malformed
        let summary: Object = [
            "outcome": outcome, "coverage": issue == nil ? "complete" : "none", "incompleteFeatures": [],
            "succeeded": passed, "skipped": skipped, "failed": entries.count - passed - skipped
        ]
        let legacy: Object = ["result": success, "returnValues": values,
                              "payload": issue?.rawValue ?? payload.joined(separator: ",")]
        var response: Object = [
            "schemaVersion": 1, "parsing": malformed ? "failed" : "passed",
            "validation": malformed ? "notRun" : (issue == nil ? "passed" : "failed"),
            "summary": summary, "results": entries, "legacy": legacy
        ]
        response["requestID"] = requestID
        if let issue { response["issue"] = ["message": issue.rawValue] }
        // 所有数值进入字典前均已验证。编码失败时也必须能由调用者读取错误。
        return (try? JSONSerialization.data(withJSONObject: response, options: [.sortedKeys, .withoutEscapingSlashes]))
            ?? Data(#"{"schemaVersion":1,"legacy":{"result":false},"issue":{"message":"Encoding failed"}}"#.utf8)
    }

    mutating func record(_ operation: String, _ key: String, on device: CommandDisplay? = nil,
                         fields: Object = [:], error: Error? = nil, skipped: Bool = false) {
        var entry = fields
        entry["operation"] = operation
        entry["feature"] = key
        entry["status"] = skipped ? "skipped" : (error == nil ? "succeeded" : "failed")
        if let target = device?.endpoint {
            entry["target"] = ["kind": "display", "displayID": target.id, "name": target.name, "UUID": target.uuid] as Object
        }
        if let error {
            entry["issue"] = ["message": error.localizedDescription]
            if !skipped { payload.append(error.localizedDescription) }
        }
        entries.append(entry)
    }

    mutating func submitted(_ text: String) {
        payload.append(text)
    }

    mutating func read(_ key: String, text: String, on device: CommandDisplay? = nil,
                       property: DisplayProperty? = nil, scale: DisplayLevel = .init()) {
        var fields: Object = ["valueSource": "unknown"]
        var legacy = ["value": text]
        var value: Any = text
        switch property {
        case .mode(.hiDPI), .main, .asleep, .connected, .mirror, .mute, .hdr, .apple(.auto):
            value = text == "on"
        case .modeNumber, .colorDepth, .displayID, .vendor, .model, .serial, .rotation, .input, .ddc:
            if let number = Int(text) { value = number }
            if case let .ddc(code) = property { fields["qualifiers"] = ["vcp": Int(code)] }
        case .apple(.nits), .apple(.ambient), .potentialEDRHeadroom, .edrHeadroom:
            if let number = Double(text), number.isFinite { value = number }
        case .level:
            fields["min"] = scale.minimum
            fields["max"] = scale.maximum
            if scale.minimum == 0, scale.maximum == 1 { fields["unit"] = "normalized" }
            legacy = ["minValue": String(scale.minimum), "maxValue": String(scale.maximum)]
            if scale.showsValue, let raw = text.split(separator: ",").first, let number = Double(raw), number.isFinite {
                value = number
                legacy["value"] = String(raw)
            } else {
                value = NSNull()
            }
        case .identifiers, .apple(.report):
            if let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)) { value = object }
        case .modes:
            if let desktop = device?.desktop {
                value = desktop.modes.enumerated().map { index, mode -> Object in
                    var row: Object = ["modeNumber": index, "width": mode.width, "height": mode.height,
                                       "refreshRate": DisplayProperty.rateLabel(mode), "hiDPI": mode.hiDPI,
                                       "current": desktop.current == mode]
                    if let report = desktop.inspections?[mode] {
                        row["colorDepth"] = report.depth
                        row["native"] = report.isNative
                        row["default"] = report.isDefault
                    }
                    return row
                }
            }
        case .rates, .inputs, .presetList:
            value = text.split(separator: "\n").map(String.init)
        case nil:
            switch key.lowercased() {
            case "lidclosed", "nightshift", "truetone": value = text == "on"
            case "lidangle", "nightshiftvalue":
                if let number = Double(text), number.isFinite { value = number }
            case "installedcolorprofileurls": value = text.split(separator: "\n").map(String.init)
            default: break
            }
        default: break
        }
        fields["value"] = value
        record("get", key, on: device, fields: fields)
        values.append(legacy)
        payload.append(text)
    }
}
