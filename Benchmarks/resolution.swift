#!/usr/bin/env swift
/**
 * [INPUT]: 单屏环境，BetterDisplay 接受本地命令。OBD_APP 可指定待测程序包。
 * [OUTPUT]: 读取主屏逻辑分辨率，报告进程启动至退出的中位数、P95 和范围。
 * [POS]: 比较同一查询的端到端时间。结果不同或命令失败即停止对比。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation
import CoreGraphics

enum ProbeError: Error { case requiresSingleDisplay, commandFailed, differentResult }
let bundle = ProcessInfo.processInfo.environment["OBD_APP"] ?? "dist/OpenBetterDisplay.app"
let commands = [
    URL(fileURLWithPath: bundle).appendingPathComponent("Contents/MacOS/OpenBetterDisplay").path,
    "/Applications/BetterDisplay.app/Contents/MacOS/BetterDisplay"
]

func request(_ path: String, expected: String) throws -> Double {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: path)
    task.arguments = ["get", "-resolution"]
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
    var count: UInt32 = 0
    guard CGGetActiveDisplayList(0, nil, &count) == .success, count == 1,
          let mode = CGDisplayCopyDisplayMode(CGMainDisplayID()) else { throw ProbeError.requiresSingleDisplay }
    let expected = "\(mode.width)x\(mode.height)"
    var samples = [[Double](), [Double]()]
    for round in 0..<22 {
        for index in [round % 2, 1 - round % 2] {
            let elapsed = try request(commands[index], expected: expected)
            if round >= 2 { samples[index].append(elapsed) }
        }
    }
    print("分辨率 / Resolution  \(expected) · 20 runs each (ms)")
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
