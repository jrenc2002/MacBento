/**
 * [INPUT]: 使用标准输入中的单行 JSON-RPC 请求，调用 DisplayQuery。
 * [OUTPUT]: 返回 MCP 初始化、探活、工具清单和只读查询结果。主屏快照和设备列表不接受选屏参数。通知不回包。
 * [POS]: 本地进程的协议边界。工具名从只读枚举派生，不解析命令行参数。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

private extension DisplayQuery {
    var toolName: String {
        switch self {
        case .mainMode: "get_main_mode"
        case .list: "list_displays"
        case .modes: "list_modes"
        case .hardware: "get_hardware"
        case .edid: "get_edid"
        }
    }

    var description: String {
        switch self {
        case .mainMode: "Read the current main mode, HiDPI and known bits per channel. Rates are in millihertz."
        case .list: "List active desktops with display IDs, UUIDs and current modes."
        case .modes: "List modes with logical and pixel sizes. Refresh rate is in millihertz."
        case .hardware: "Read available brightness, contrast and volume in percent, mute and DDC input code."
        case .edid: "Read the EDID in Base64. It may include the hardware serial number."
        }
    }

    var tool: [String: Any] {
        var schema: [String: Any] = ["type": "object", "additionalProperties": false, "properties": [:]]
        if requiresSelector {
            schema["properties"] = ["display": ["type": "string", "minLength": 1,
                                                "description": "Display ID or UUID from list_displays"]]
            schema["required"] = ["display"]
        }
        return ["name": toolName, "description": description, "inputSchema": schema,
                "annotations": ["readOnlyHint": true, "destructiveHint": false]]
    }
}

@MainActor
final class DisplayMCP {
    typealias Object = [String: Any]
    private enum State { case new, initializing, ready }
    private var state = State.new

    func serve() async throws {
        for try await line in FileHandle.standardInput.bytes.lines {
            if let response = await reply(to: Data(line.utf8)) {
                var data = try JSONSerialization.data(withJSONObject: response, options: [.withoutEscapingSlashes])
                data.append(0x0A)
                try FileHandle.standardOutput.write(contentsOf: data)
            }
        }
    }

    func reply(to line: Data) async -> Object? {
        var requestID: Any = NSNull()
        func failure(_ code: Int, _ message: String) -> Object {
            ["jsonrpc": "2.0", "id": requestID, "error": ["code": code, "message": message]]
        }
        func success(_ result: Object) -> Object {
            ["jsonrpc": "2.0", "id": requestID, "result": result]
        }

        guard let raw = try? JSONSerialization.jsonObject(with: line, options: .fragmentsAllowed) else {
            return failure(-32700, "Parse error")
        }
        guard let request = raw as? Object, request["jsonrpc"] as? String == "2.0",
              let method = request["method"] as? String else { return failure(-32600, "Invalid request") }
        guard let id = request["id"] else {
            if method == "notifications/initialized", state == .initializing { state = .ready }
            return nil
        }
        guard id is String || (id is NSNumber && CFGetTypeID(id as CFTypeRef) != CFBooleanGetTypeID()) else {
            return failure(-32600, "Invalid request ID")
        }
        requestID = id
        guard let params = (request["params"] ?? Object()) as? Object else {
            return failure(-32602, "Invalid params")
        }
        switch method {
        case "initialize":
            guard state == .new, let requested = params["protocolVersion"] as? String else {
                return failure(-32602, "Invalid initialization")
            }
            state = .initializing
            let version = requested == "2025-06-18" ? requested : "2025-11-25"
            let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
            return success(["protocolVersion": version, "capabilities": ["tools": ["listChanged": false]],
                            "serverInfo": ["name": "MacBento", "version": build]])
        case "ping": return success([:])
        case "tools/list", "tools/call":
            guard state == .ready else { return failure(-32002, "Server not initialized") }
            if method == "tools/list" { return success(["tools": DisplayQuery.allCases.map(\.tool)]) }
            guard let name = params["name"] as? String,
                  let query = DisplayQuery.allCases.first(where: { $0.toolName == name }),
                  let args = (params["arguments"] ?? Object()) as? Object else {
                return failure(-32602, "Unknown tool or invalid arguments")
            }
            let selector = args["display"] as? String
            guard query.requiresSelector ? args.count == 1 && selector?.isEmpty == false : args.isEmpty else {
                return failure(-32602, "Invalid display arguments")
            }
            do {
                let data = try await query.read(selector)
                return success(["content": [["type": "text", "text": String(decoding: data, as: UTF8.self)]]])
            } catch {
                return success(["content": [["type": "text", "text": error.localizedDescription]], "isError": true])
            }
        default: return failure(-32601, "Method not found")
        }
    }
}
