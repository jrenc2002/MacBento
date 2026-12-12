/**
 * [INPUT]: Receiver 的私网目标与用户选定的传输方式，电视返回的 JSON 帧。
 * [OUTPUT]: TVProtocol 生成配对、遥控报文并解码设备事件，不发送网络请求。
 * [POS]: 电视协议的离线边界。LG 提供状态反馈，三星只报告按键发送结果。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct TVProtocol {
    enum Action {
        case louder, quieter, mute, unmute, power, input(String), inputs, volume
        case source, up, down, left, right, enter, home, back
    }

    enum Event: Equatable {
        case paired(String?), rejected, unsupported, inputs([String: String])
        case volume(Int?, Bool?), ignore
    }

    let device: Receiver
    let secure: Bool
    var samsung: Bool { device.kind == .tizen }
    var port: Int { (samsung ? 8001 : 3000) + (secure ? 1 : 0) }
    var account: String { "\(device.kind.rawValue)@\(device.host):\(port)" }

    init(device: Receiver, secure: Bool) throws {
        guard device.kind.remote else { throw Receiver.Failure.incompatible }
        self.device = device
        self.secure = secure
    }

    func address(token: String?) throws -> URL {
        var url = URLComponents()
        url.scheme = secure ? "wss" : "ws"
        url.host = device.host
        url.port = port
        url.path = "/"
        if samsung {
            url.path = "/api/v2/channels/samsung.remote.control"
            let name = Data("OpenBetterDisplay".utf8).base64EncodedString()
            var query = [URLQueryItem(name: "name", value: name)]
            if let token { query.append(.init(name: "token", value: token)) }
            url.queryItems = query
        }
        guard let target = url.url else { throw Receiver.Failure.address }
        return target
    }

    private func text(_ message: [String: Any]) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: message), as: UTF8.self)
    }

    func registration(token: String?) throws -> String? {
        guard !samsung else { return nil }
        let permissions = ["CONTROL_AUDIO", "CONTROL_INPUT_TV", "READ_INPUT_DEVICE_LIST", "CONTROL_POWER"]
        var payload: [String: Any] = [
            "pairingType": "PROMPT", "forcePairing": false,
            "manifest": ["manifestVersion": 1, "appVersion": "1.0", "permissions": permissions] as [String: Any]
        ]
        if let token { payload["client-key"] = token }
        return try text(["id": "pair", "type": "register", "payload": payload])
    }

    // MARK: - 按键与状态请求

    func frame(_ action: Action) throws -> String {
        if samsung {
            let key: String
            switch action {
            case .louder: key = "VOLUP"
            case .quieter: key = "VOLDOWN"
            case .mute: key = "MUTE"
            case .power: key = "POWER"
            case .source: key = "SOURCE"
            case .up: key = "UP"
            case .down: key = "DOWN"
            case .left: key = "LEFT"
            case .right: key = "RIGHT"
            case .enter: key = "ENTER"
            case .home: key = "HOME"
            case .back: key = "RETURN"
            default: throw Receiver.Failure.unavailable
            }
            let params = ["Cmd": "Click", "TypeOfRemote": "SendRemoteKey",
                          "DataOfCmd": "KEY_" + key, "Option": "false"]
            return try text(["method": "ms.remote.control", "params": params])
        }

        let uri: String
        var payload: [String: Any] = [:]
        switch action {
        case .louder: uri = "audio/volumeUp"
        case .quieter: uri = "audio/volumeDown"
        case .mute: uri = "audio/setMute"; payload["mute"] = true
        case .unmute: uri = "audio/setMute"; payload["mute"] = false
        case .power: uri = "system/turnOff"
        case .inputs: uri = "tv/getExternalInputList"
        case .input(let id): uri = "tv/switchInput"; payload["inputId"] = id
        case .volume: uri = "audio/getVolume"
        default: throw Receiver.Failure.unavailable
        }
        return try text(["id": UUID().uuidString, "uri": "ssap://" + uri, "type": "request", "payload": payload])
    }

    // MARK: - 电视事件

    func event(_ bytes: Data) throws -> Event {
        guard let json = try JSONSerialization.jsonObject(with: bytes) as? [String: Any] else {
            throw Receiver.Failure.incompatible
        }
        if samsung {
            switch json["event"] as? String {
            case "ms.channel.connect":
                let token = (json["data"] as? [String: Any])?["token"]
                return .paired((token as? String) ?? (token as? Int).map(String.init))
            case "ms.channel.unauthorized", "ms.channel.timeOut": return .rejected
            case "ms.error": return .unsupported
            default: return .ignore
            }
        }
        let payload = json["payload"] as? [String: Any] ?? [:]
        switch json["type"] as? String {
        case "registered":
            guard let token = payload["client-key"] as? String, !token.isEmpty else { return .rejected }
            return .paired(token)
        case "error": return json["id"] as? String == "pair" ? .rejected : .unsupported
        case "response":
            if payload["returnValue"] as? Bool == false { return .unsupported }
            if let inputs = payload["devices"] as? [[String: Any]] {
                var names = [String: String]()
                for input in inputs {
                    guard let id = input["id"] as? String else { continue }
                    names[id] = input["label"] as? String ?? id
                }
                return .inputs(names)
            }
            let status = payload["volumeStatus"] as? [String: Any] ?? payload
            let muted = (status["muteStatus"] ?? status["muted"]) as? Bool
            let level = (status["volume"] as? Int).flatMap { $0 >= 0 ? $0 : nil }
            if level != nil || muted != nil { return .volume(level, muted) }
            return .ignore
        default: return .ignore
        }
    }
}
