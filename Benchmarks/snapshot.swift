#!/usr/bin/env swift
/**
 * [INPUT]: MACBENTO_APP 指定 MacBento。通过管道发送只读请求，CoreGraphics 提供主屏尺寸和刷新率。
 * [OUTPUT]: 比较新进程与已初始化会话的主屏模式耗时。校验请求编号、桌面与两路 JSON 原文，单列建连与首次读取。
 * [POS]: 本机脚本性能验证。不启动窗口，不发送写入，不把会话预热后的读数当作启动耗时。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation
import CoreGraphics

enum Failure: Error { case arguments, response, changed, timeout }
typealias Object = [String: Any]
let clock = ContinuousClock()
let bundle = ProcessInfo.processInfo.environment["MACBENTO_APP"] ?? "dist/MacBento.app"
let executable = URL(fileURLWithPath: bundle).appendingPathComponent("Contents/MacOS/MacBento")

func measure<T>(_ task: () throws -> T) rethrows -> (T, Double) {
    let start = clock.now
    let result = try task()
    let delta = start.duration(to: clock.now).components
    return (result, Double(delta.seconds) * 1000 + Double(delta.attoseconds) / 1e15)
}

func once() throws -> String {
    let child = Process(), output = Pipe()
    child.executableURL = executable
    child.arguments = ["--cli", "main-mode"]
    child.standardOutput = output
    let ended = DispatchSemaphore(value: 0)
    child.terminationHandler = { _ in ended.signal() }
    try child.run()
    let bytes = output.fileHandleForReading.readDataToEndOfFile()
    ended.wait()
    guard child.terminationStatus == 0, bytes.last == 10 else { throw Failure.response }
    return String(decoding: bytes.dropLast(), as: UTF8.self)
}

struct Session {
    let child = Process(), input = Pipe(), output = Pipe()

    func start() throws {
        child.executableURL = executable
        child.arguments = ["--mcp"]
        child.standardInput = input
        child.standardOutput = output
        try child.run()
        let intro = try call(0, method: "initialize", params: [
            "protocolVersion": "2025-11-25", "capabilities": Object(),
            "clientInfo": ["name": "MacBento benchmark", "version": "1"]
        ])
        guard intro["protocolVersion"] as? String == "2025-11-25" else { throw Failure.response }
        try input.fileHandleForWriting.write(contentsOf: Data("{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}\n".utf8))
    }

    func close() {
        try? input.fileHandleForWriting.close()
        if child.isRunning { child.waitUntilExit() }
    }

    func call(_ id: Int, method: String, params: Object) throws -> Object {
        let request: Object = ["jsonrpc": "2.0", "id": id, "method": method, "params": params]
        var line = try JSONSerialization.data(withJSONObject: request)
        line.append(10)
        try input.fileHandleForWriting.write(contentsOf: line)
        let stream = output.fileHandleForReading
        var data = Data()
        while data.last != 10 {
            var fd = pollfd(fd: stream.fileDescriptor, events: Int16(POLLIN), revents: 0)
            guard poll(&fd, 1, 5000) > 0 else { throw Failure.timeout }
            let bytes = stream.availableData
            guard !bytes.isEmpty, data.count + bytes.count <= 65_536 else { throw Failure.response }
            data.append(bytes)
        }
        guard let reply = try JSONSerialization.jsonObject(with: data) as? Object,
              reply["id"] as? Int == id, let result = reply["result"] as? Object,
              result["isError"] as? Bool != true else { throw Failure.response }
        return result
    }

    func read(_ id: Int) throws -> String {
        let result = try call(id, method: "tools/call", params: ["name": "get_main_mode", "arguments": Object()])
        guard let rows = result["content"] as? [Object], rows.count == 1,
              let text = rows.first?["text"] as? String else { throw Failure.response }
        return text
    }
}

func run() throws {
    guard CommandLine.arguments.count == 1 else { throw Failure.arguments }
    let id = CGMainDisplayID()
    guard let mode = CGDisplayCopyDisplayMode(id) else { throw Failure.changed }
    let session = Session()
    defer { session.close() }
    let setup = try measure { try session.start() }.1
    let (reference, first) = try measure { try session.read(1) }
    guard let json = try JSONSerialization.jsonObject(with: Data(reference.utf8)) as? Object,
          let fields = json["mode"] as? [String: Int],
          fields["width"] == mode.width, fields["height"] == mode.height,
          fields["pixelWidth"] == mode.pixelWidth, fields["pixelHeight"] == mode.pixelHeight,
          fields["milliHz"] == Int((mode.refreshRate * 1000).rounded()) else { throw Failure.changed }

    var samples = [[Double](), [Double]()]
    for round in 0..<22 {
        for index in [round % 2, 1 - round % 2] {
            let (answer, elapsed) = try measure { try index == 0 ? once() : session.read(round + 2) }
            guard answer.utf8.elementsEqual(reference.utf8) else { throw Failure.response }
            if round >= 2 { samples[index].append(elapsed) }
        }
    }
    guard id == CGMainDisplayID(), let after = CGDisplayCopyDisplayMode(id),
          after.ioDisplayModeID == mode.ioDisplayModeID else { throw Failure.changed }
    print(String(format: "会话启动 / Setup %.3f ms · 首次读取 / First read %.3f ms", setup, first))
    for (name, times) in zip(["CLI", "MCP"], samples) {
        let values = times.sorted()
        print(String(format: "%@ · 20 · 中位数 / Median %.3f ms · P95 %.3f ms", name,
                     (values[9] + values[10]) / 2, values[18]))
    }
}

do { try run() } catch {
    FileHandle.standardError.write(Data("无法对比 / Comparison unavailable  \(error)\n".utf8))
    exit(1)
}
