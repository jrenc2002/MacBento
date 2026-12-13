/**
 * [INPUT]: JSONInput 给出有序命令参数。DisplayRequest 提供快照范围。仅结构化模式列表追加逐档报告。LidCommand 和 SystemColorCommand 校验各自的操作。
 * [OUTPUT]: JSONCommand 返回可写入标准输出的 JSONReply。模式编号以整数回显。逐项保留错误，组合命令只写入一次。
 * [POS]: CLI 的结构化入口。显示器硬件仍由 DisplayWrite 访问。组合请求重新枚举原屏，不重新解释主屏或鼠标位置。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

@MainActor
enum JSONCommand {
    static func handles(_ args: [String]) -> Bool { JSONInput.handles(args) }

    static func respond(_ args: [String], screens: ((DisplayCatalog.Query) -> [DisplayInfo])? = nil,
                        write: (DisplayWrite, DisplayInfo) async throws -> Void = { try await $0.submit(to: $1) },
                        read: (DisplayProperty, CommandDisplay, DisplayLevel) async throws -> String = {
                            try await $0.read($1, scale: $2)
                        }) async -> JSONReply {
        var input = JSONInput()
        var reply = JSONReply()
        var keys = [String]()
        do {
            try input.parse(args)
            let arguments = input.arguments
            if case let .values(keys)? = LidCommand(arguments) {
                let state = LidReading.read()
                for (name, field) in zip(input.names, keys) {
                    do { reply.read(name, text: try LidCommand.values([field]).output(state)) }
                    catch { reply.record("get", name, error: error) }
                }
            } else if let global = SystemColorCommand(arguments) {
                reply = await color(global, input: input)
            } else if arguments.count == 2, arguments[0] == "get",
                      arguments[1].lowercased() == "-installedcolorprofileurls" {
                let urls = DisplayProfile.installed().map { $0.id.absoluteString }
                reply.read(input.names[0], text: urls.joined(separator: "\n"))
            } else {
                var fields = [(String, String?)]()
                guard let request = DisplayRequest(arguments, onFields: { fields = $0 }) else {
                    throw JSONInput.Issue.invalid
                }
                let names = input.names
                keys = fields.map { key, _ in names.first { $0.lowercased() == key } ?? key }
                let load = screens ?? { DisplayCatalog.screens($0) }
                var query = request.catalogQuery
                if request.properties.contains(.modes) { query.inspectModes = true }
                let desktops = load(query)
                if let change = request.write {
                    let matches = try request.target.select(desktops, requireUnique: true)
                    let screen = matches[0]
                    let device = CommandDisplay(screen)
                    let properties = fields.compactMap { key, _ in
                        key == "changeinputsource" ? .input : DisplayProperty(key: key)
                    }
                    guard properties.count == fields.count else { throw JSONInput.Issue.invalid }
                    do {
                        try await write(change, screen)
                    } catch {
                        for key in keys {
                            reply.record("set", key, on: device, fields: ["writeState": "unknown"], error: error)
                            if input.readback { reply.record("get", key, on: device, error: error, skipped: true) }
                        }
                        reply.requestID = input.requestID
                        return reply
                    }

                    for (key, field) in zip(keys, fields) {
                        var details: JSONReply.Object = ["writeState": change.verifiesResult ? "confirmed" : "submitted"]
                        details["requestedValue"] = requested(change, field.1)
                        reply.record("set", key, on: device, fields: details)
                    }
                    if input.readback {
                        let after = load(query)
                        let same = after.filter { $0.id == screen.id && $0.uuid == screen.uuid }
                        if same.count == 1, let current = same.first {
                            await collect(keys, properties, CommandDisplay(current), request.scale, &reply, read)
                        } else {
                            for key in keys { reply.record("get", key, on: device, error: HardwareError.noDevice) }
                        }
                    } else {
                        reply.submitted(change.successText)
                    }
                } else {
                    var devices = desktops.map(CommandDisplay.init)
                    if screens == nil, request.target.needsPanel,
                       let panel = AdvancedDisplayAPI.missingBuiltIn(among: desktops) {
                        devices.append(CommandDisplay(panel))
                    }
                    for device in try request.target.matching(devices) {
                        await collect(keys, request.properties, device, request.scale, &reply, read)
                    }
                }
            }
        } catch let reason as JSONInput.Issue {
            reply.issue = reason
        } catch {
            // 找不到设备或写入时目标不唯一。参数已经通过校验。
            for operation in input.operations {
                for key in keys {
                    reply.record(operation, key, error: error, skipped: operation != input.operations.first)
                }
            }
        }
        reply.requestID = input.requestID
        return reply
    }

    private static func collect(_ keys: [String], _ properties: [DisplayProperty], _ device: CommandDisplay,
                                _ scale: DisplayLevel, _ reply: inout JSONReply,
                                _ read: (DisplayProperty, CommandDisplay, DisplayLevel) async throws -> String) async {
        for (key, property) in zip(keys, properties) {
            do {
                let text = try await read(property, device, scale)
                reply.read(key, text: text, on: device, property: property, scale: scale)
            } catch {
                reply.record("get", key, on: device, error: error)
            }
        }
    }

    private static func requested(_ change: DisplayWrite, _ original: String?) -> Any? {
        switch change {
        case .mode(let mode):
            if let number = mode.number { return number }
            return original
        case .adjustment(.rotation(let value, _)): return value
        case .adjustment(.hdr(let value)), .mute(let value), .autoBrightness(let value): return value
        case .input(let number): return number
        case .level(_, let ratio), .offset(_, let ratio): return ratio
        }
    }

    private static func color(_ command: SystemColorCommand, input: JSONInput) async -> JSONReply {
        var reply = JSONReply()
        let names = input.names
        let keys: [SystemColorCommand.Key]
        switch command {
        case .read(let fields): keys = fields
        case .write(let key, _), .toggle(let key):
            let operation = input.operations[0]
            do {
                let text = try await command.execute()
                var fields: JSONReply.Object = ["writeState": "confirmed"]
                if case .write(_, let value) = command {
                    if key == .warmth { fields["requestedValue"] = value }
                    else { fields["requestedValue"] = value == 1 }
                }
                reply.record(operation, names[0], fields: fields)
                guard input.readback else { reply.submitted(text); return reply }
                keys = [key]
            } catch {
                reply.record(operation, names[0], fields: ["writeState": "unknown"], error: error)
                if input.readback { reply.record("get", names[0], error: error, skipped: true) }
                return reply
            }
        }
        let state = await SystemColor().read()
        for (name, key) in zip(names, keys) {
            do { reply.read(name, text: try key.value(state)) }
            catch { reply.record("get", name, error: error) }
        }
        return reply
    }
}
