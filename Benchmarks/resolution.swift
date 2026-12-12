#!/usr/bin/env swift
/**
 * [INPUT]: 两个本地程序包接受相同查询。默认只测单屏，多屏时用 --main-display 明确选择主屏。
 * [OUTPUT]: 读取主屏逻辑分辨率，报告进程启动至退出的中位数、P95 和范围。
 * [POS]: 比较同一查询的端到端时间。输出不符、命令失败或前后主屏状态不同均丢弃本轮。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation
import CoreGraphics

enum ProbeError: Error { case invalidArguments, requiresSingleDisplay, noDisplay, commandFailed, differentResult, displayChanged }
let bundle = ProcessInfo.processInfo.environment["MACBENTO_APP"] ?? "dist/MacBento.app"
let commands = [
    URL(fileURLWithPath: bundle).appendingPathComponent("Contents/MacOS/MacBento").path,
    "/Applications/BetterDisplay.app/Contents/MacOS/BetterDisplay"
]

struct Desktop: Equatable {
    let count: UInt32
    let main: CGDirectDisplayID
    let resolution: String

    init() throws {
        var active: UInt32 = 0
        let id = CGMainDisplayID()
        guard CGGetActiveDisplayList(0, nil, &active) == .success, active > 0,
              let mode = CGDisplayCopyDisplayMode(id) else { throw ProbeError.noDisplay }
        count = active
        main = id
        resolution = "\(mode.width)x\(mode.height)"
    }
}

func request(_ path: String, arguments: [String], expected: String) throws -> Double {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: path)
    task.arguments = arguments
    let output = Pipe()
    task.standardOutput = output
    let done = DispatchSemaphore(value: 0)
    task.terminationHandler = { _ in done.signal() }
    let start = DispatchTime.now().uptimeNanoseconds
    try task.run()
    let bytes = output.fileHandleForReading.readDataToEndOfFile()
    done.wait()
    let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
    guard task.terminationStatus == 0 else { throw ProbeError.commandFailed }
    guard String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == expected
    else { throw ProbeError.differentResult }
    return elapsed
}

func run() throws {
    let options = Array(CommandLine.arguments.dropFirst())
    guard options.isEmpty || options == ["--main-display"] else { throw ProbeError.invalidArguments }
    let desktop = try Desktop()
    guard desktop.count == 1 || !options.isEmpty else { throw ProbeError.requiresSingleDisplay }
    let query = options.isEmpty ? ["get", "-resolution"] : ["get", "-displayWithMainStatus", "-resolution"]
    var samples = [[Double](), [Double]()]
    for round in 0..<22 {
        for index in [round % 2, 1 - round % 2] {
            let elapsed = try request(commands[index], arguments: query, expected: desktop.resolution)
            if round >= 2 { samples[index].append(elapsed) }
        }
    }
    guard try Desktop() == desktop else { throw ProbeError.displayChanged }
    print("活动屏幕 / Active displays  \(desktop.count) · \(query.joined(separator: " "))")
    print("分辨率 / Resolution  \(desktop.resolution) · 20 runs each (ms)")
    for index in commands.indices {
        let values = samples[index].sorted()
        print(URL(fileURLWithPath: commands[index]).lastPathComponent)
        print(String(format: "中位数 / Median %.2f   P95 %.2f   范围 / Range %.2f–%.2f",
                     (values[9] + values[10]) / 2, values[18], values[0], values[19]))
    }
}

do { try run() } catch {
    FileHandle.standardError.write(Data("无法对比 / Comparison unavailable  \(error)\n".utf8))
    exit(1)
}
