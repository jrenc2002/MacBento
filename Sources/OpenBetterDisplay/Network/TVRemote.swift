/**
 * [INPUT]: TVProtocol 提供报文，PairingVault 保存电视签发的凭据。
 * [OUTPUT]: TVRemote 维护单个遥控会话，发布配对进度与电视实际返回的状态。
 * [POS]: 只在用户点击后建立连接。离开面板即关闭会话，不自动重试或降级。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation
import Combine

@MainActor
final class TVRemote: ObservableObject {
    enum Phase { case idle, pairing, ready }

    @Published private(set) var phase = Phase.idle
    @Published private(set) var notice: String?
    @Published private(set) var volume: Int?
    @Published private(set) var muted: Bool?
    @Published private(set) var inputs: [String: String] = [:]
    private var socket: URLSessionWebSocketTask?
    private var endpoint: TVProtocol?
    private var session: URLSession?
    private var loop: Task<Void, Never>?
    private var deadline: Task<Void, Never>?

    func disconnect(_ reason: String? = nil) {
        deadline?.cancel()
        loop?.cancel()
        socket?.cancel(with: .goingAway, reason: nil)
        session?.invalidateAndCancel()
        socket = nil
        session = nil
        endpoint = nil
        loop = nil
        deadline = nil
        phase = .idle
        notice = reason
        volume = nil
        muted = nil
        inputs = [:]
    }

    func forget(_ tv: TVProtocol) {
        disconnect()
        loop = Task {
            do {
                try await PairingVault.shared.forget(tv.account)
                if !Task.isCancelled { notice = "已清除本机保存的配对凭据。" }
            } catch {
                if !Task.isCancelled { notice = "无法清除配对凭据，请检查钥匙串权限。" }
            }
        }
    }

    func connect(_ tv: TVProtocol) {
        disconnect()
        phase = .pairing
        endpoint = tv
        deadline = Task {
            do { try await Task.sleep(for: .seconds(45)) } catch { return }
            if !Task.isCancelled { disconnect("配对超时。请确认电视已开机并允许遥控。") }
        }
        loop = Task {
            do {
                let previous = try await PairingVault.shared.read(tv.account)
                try Task.checkCancellation()
                let target = try tv.address(token: previous)
                let session = tv.device.session()
                let task = session.webSocketTask(with: target)
                self.session = session
                socket = task
                task.maximumMessageSize = 512 * 1024
                task.resume()
                if let request = try tv.registration(token: previous) {
                    try await task.send(.string(request))
                }
                while !Task.isCancelled {
                    let message = try await task.receive()
                    try Task.checkCancellation()
                    let bytes: Data
                    switch message {
                    case .data(let data): bytes = data
                    case .string(let text): bytes = Data(text.utf8)
                    @unknown default: continue
                    }
                    try await receive(tv.event(bytes), previous: previous, tv: tv)
                }
            } catch {
                if !Task.isCancelled { disconnect(Self.explain(error)) }
            }
        }
    }

    // MARK: - 隔离配对与遥控

    private func receive(_ event: TVProtocol.Event, previous: String?, tv: TVProtocol) async throws {
        switch event {
        case .paired(let token):
            guard phase == .pairing else { return }
            deadline?.cancel()
            if let token, !token.isEmpty, token != previous {
                try await PairingVault.shared.store(token, for: tv.account)
                try Task.checkCancellation()
            }
            phase = .ready
            if !tv.samsung {
                send(.inputs)
                send(.volume)
            }
        case .rejected:
            disconnect("电视拒绝配对。请在电视上允许连接，或清除旧凭据后重试。")
        case .unsupported:
            if phase == .pairing { disconnect("电视不支持此次配对。") }
            else { notice = "电视拒绝了指令。请检查固件版本及遥控权限。" }
        case .inputs(let names):
            if phase == .ready { inputs = names }
        case .volume(let value, let muted):
            if phase == .ready {
                volume = value
                self.muted = muted
            }
        case .ignore: break
        }
    }

    func send(_ action: TVProtocol.Action) {
        guard phase == .ready, let socket, let endpoint else { return }
        notice = nil
        Task {
            guard socket === self.socket else { return }
            do {
                try await socket.send(.string(endpoint.frame(action)))
                guard socket === self.socket, !endpoint.samsung else { return }
                switch action {
                case .louder, .quieter, .mute, .unmute:
                    try await socket.send(.string(endpoint.frame(.volume)))
                default: break
                }
            } catch {
                if socket === self.socket { disconnect(Self.explain(error)) }
            }
        }
    }

    // 错误对象可能包含带凭据的请求地址。向界面只发布固定文案。
    nonisolated static func explain(_ error: Error) -> String {
        let code = error as NSError
        if code.domain == NSOSStatusErrorDomain { return "无法访问系统钥匙串。请检查访问权限。" }
        if code.domain == NSURLErrorDomain, (-1206 ... -1200).contains(code.code) {
            return "系统无法验证电视证书。仅提供自签名证书的机型无法建立加密连接。"
        }
        return "未能保持连接。请检查电视电源、网络权限、设备类型和端口。"
    }
}
