/**
 * [INPUT]: 依赖 Foundation 的 HTTP 传输与解码。用户提供协议和局域网 IPv4 地址。
 * [OUTPUT]: Receiver 为全部设备校验内网地址，为 Yamaha 和 Philips 生成 HTTP 请求。
 * [POS]: Network 的设备入口。与电视遥控共用拒绝重定向的临时会话。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct Receiver {
    enum Kind: String, CaseIterable {
        case musicCast = "Yamaha MusicCast"
        case jointSpace = "Philips JointSpace"
        case webOS = "LG webOS"
        case tizen = "Samsung Tizen"

        var remote: Bool { self == .webOS || self == .tizen }
    }

    enum Change {
        case volume(Int), mute(Bool), input(String), power(Bool)
    }

    enum Failure: LocalizedError {
        case address, incompatible, unavailable, rejected(Int), http(Int)

        var errorDescription: String? {
            switch self {
            case .address: return "请输入局域网 IPv4 地址，无需协议或端口。"
            case .incompatible: return "无法识别设备响应。请核对设备类型与接口版本。"
            case .unavailable: return "设备未开放此操作。请刷新后重试。"
            case .rejected(let code): return "接收机拒绝请求，设备错误码为 \(code)。"
            case .http(let status): return "设备返回 HTTP \(status)，请核对设备类型和网络设置。"
            }
        }
    }

    struct Volume {
        let value: Int
        let range: ClosedRange<Int>
        let step: Int

        init?(_ value: Int, min: Int, max: Int, step: Int) {
            guard min >= 0, max > min, max <= Int(UInt16.max),
                  step > 0, step <= max - min,
                  (min...max).contains(value), (value - min).isMultiple(of: step) else { return nil }
            self.value = value
            self.range = min...max
            self.step = step
        }
    }

    struct State {
        let volume: Volume?
        let muted: Bool?
        var power: Bool?
        var input: String?
        var choices: [String] = []
    }

    let kind: Kind
    let host: String

    init(host: String, kind: Kind) throws {
        let address = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let octets = address.split(separator: ".", omittingEmptySubsequences: false).compactMap { UInt8($0) }
        guard octets.count == 4, octets.map(String.init).joined(separator: ".") == address,
              octets[0] == 10 || (octets[0] == 172 && (16...31).contains(octets[1])) ||
              (octets[0] == 192 && octets[1] == 168) else { throw Failure.address }
        self.host = address
        self.kind = kind
    }

    // MARK: - 协议读取

    private struct TVVolume: Decodable {
        let current, min, max: Int
        let muted: Bool
    }

    private struct ResultCode: Decodable {
        let response_code: Int
    }

    private struct Features: Decodable {
        struct Zone: Decodable {
            struct Range: Decodable {
                let id: String
                let min, max, step: Double
            }
            let id: String
            let func_list, input_list: [String]?
            let range_step: [Range]?
        }
        let zone: [Zone]
    }

    private struct Status: Decodable {
        let power, input: String?
        let mute: Bool?
        let volume, max_volume, disable_flags: Int?
    }

    func check(_ data: Data) throws {
        let code = try JSONDecoder().decode(ResultCode.self, from: data).response_code
        guard code == 0 else { throw Failure.rejected(code) }
    }

    func decode(_ data: Data, features: Data? = nil) throws -> State {
        let decoder = JSONDecoder()
        if kind == .jointSpace {
            let tv = try decoder.decode(TVVolume.self, from: data)
            guard let volume = Volume(tv.current, min: tv.min, max: tv.max, step: 1) else {
                throw Failure.incompatible
            }
            return State(volume: volume, muted: tv.muted)
        }
        try check(data)
        guard let features else { throw Failure.incompatible }
        try check(features)
        let status = try decoder.decode(Status.self, from: data)
        let zones = try decoder.decode(Features.self, from: features).zone
        guard let main = zones.first(where: { $0.id == "main" }) else { throw Failure.incompatible }
        let functions = Set(main.func_list ?? [])
        let disabled = status.disable_flags ?? 0
        var volume: Volume?
        if functions.contains("volume"), disabled & 1 == 0,
           let current = status.volume, let range = main.range_step?.first(where: { $0.id == "volume" }),
           let minimum = Int(exactly: range.min), let maximum = Int(exactly: range.max),
           let step = Int(exactly: range.step) {
            volume = Volume(current, min: minimum, max: min(maximum, status.max_volume ?? maximum), step: step)
        }
        let power = functions.contains("power") ? ["on": true, "standby": false][status.power ?? ""] : nil
        let muted = functions.contains("mute") && disabled & 2 == 0 ? status.mute : nil
        return State(volume: volume, muted: muted, power: power, input: status.input,
                     choices: Set(main.input_list ?? []).sorted())
    }

    // MARK: - 生成设备命令

    private func request(_ command: String, query: [URLQueryItem]? = nil, body: Data? = nil) throws -> URLRequest {
        guard !kind.remote else { throw Failure.incompatible }
        var url = URLComponents()
        url.scheme = "http"
        url.host = host
        url.port = kind == .musicCast ? 80 : 1925
        url.path = kind == .musicCast ? "/YamahaExtendedControl/v1/" + command : "/1/audio/volume"
        url.queryItems = query
        guard let target = url.url else { throw Failure.address }
        var request = URLRequest(url: target, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 5)
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        return request
    }

    func writeRequest(_ change: Change, state: State) throws -> URLRequest {
        func set(_ name: String, _ key: String, _ value: String) throws -> URLRequest {
            try request("main/set" + name, query: [.init(name: key, value: value)])
        }

        switch change {
        case .mute(let mute):
            guard state.muted != nil else { throw Failure.unavailable }
            if kind == .jointSpace { return try request("", body: JSONEncoder().encode(["muted": mute])) }
            return try set("Mute", "enable", String(mute))
        case .volume(let value):
            guard let volume = state.volume, volume.range.contains(value),
                  (value - volume.range.lowerBound).isMultiple(of: volume.step) else { throw Failure.unavailable }
            if kind == .jointSpace { return try request("", body: JSONEncoder().encode(["current": value])) }
            return try set("Volume", "volume", String(value))
        case .power(let on):
            guard kind == .musicCast, state.power != nil else { throw Failure.unavailable }
            return try set("Power", "power", on ? "on" : "standby")
        case .input(let input):
            guard kind == .musicCast, state.choices.contains(input) else { throw Failure.unavailable }
            return try set("Input", "input", input)
        }
    }

    // MARK: - 一次用户操作只访问一台设备

    func session() -> URLSession {
        let settings = URLSessionConfiguration.ephemeral
        settings.urlCredentialStorage = nil
        settings.httpCookieStorage = nil
        settings.urlCache = nil
        if !kind.remote { settings.timeoutIntervalForResource = 8 }
        return URLSession(configuration: settings, delegate: NoRedirect(), delegateQueue: nil)
    }

    func refresh(after change: Change? = nil, state: State? = nil) async throws -> State {
        let session = session()
        defer { session.finishTasksAndInvalidate() }
        func send(_ command: URLRequest) async throws -> Data {
            let (data, response) = try await session.data(for: command)
            guard let http = response as? HTTPURLResponse else { throw Failure.incompatible }
            guard (200...299).contains(http.statusCode) else { throw Failure.http(http.statusCode) }
            return data
        }
        if let change {
            guard let state else { throw Failure.unavailable }
            let reply = try await send(writeRequest(change, state: state))
            if kind == .musicCast { try check(reply) }
        }
        let status = try await send(request("main/getStatus"))
        let features = kind == .musicCast ? try await send(request("system/getFeatures")) : nil
        return try decode(status, features: features)
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
}
