#!/usr/bin/env swift
/**
 * [INPUT]: MACBENTO_APP 指定被测版，MACBENTO_BASELINE 可指定旧版作对照。默认与 BetterDisplay 比较单屏查询。
 * [OUTPUT]: 读取主屏逻辑分辨率，报告进程启动至退出的中位数、P95 和范围。--mode-list 比对两版主屏模式列表。--json 比较同版文本与 JSON，或对照两版 MacBento 的完整 JSON。
 * [POS]: 用 --main-display 明确选主屏。跨应用时要求路径不同。输出不符、命令失败或桌面变化时拒绝比较。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation
import CoreGraphics

enum ProbeError: Error { case invalidArguments, requiresSingleDisplay, noDisplay, commandFailed, differentResult, displayChanged }
func executable(_ bundle: String) -> String {
    URL(fileURLWithPath: bundle).appendingPathComponent("Contents/MacOS/MacBento")
        .resolvingSymlinksInPath().path
}

let environment = ProcessInfo.processInfo.environment
let baseline = environment["MACBENTO_BASELINE"]
let commands = [
    executable(environment["MACBENTO_APP"] ?? "dist/MacBento.app"),
    baseline.map(executable) ?? "/Applications/BetterDisplay.app/Contents/MacOS/BetterDisplay"
]
let names = ["MacBento", baseline == nil ? "BetterDisplay" : "MacBento baseline"]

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

// JSON 的解码核验放在计时结束后，同一请求必须包含主屏身份与正确的尺寸。
struct StructuredReply: Decodable {
    struct Result: Decodable {
        struct Target: Decodable { let displayID: UInt32 }
        let target: Target
        let status, feature, value: String
    }
    let schemaVersion: Int
    let results: [Result]

    func matches(_ desktop: Desktop) -> Bool {
        guard schemaVersion == 1, results.count == 1, let result = results.first else { return false }
        return result.target.displayID == desktop.main && result.feature == "resolution" &&
            result.value == desktop.resolution && result.status == "succeeded"
    }
}

func request(_ path: String, arguments: [String], desktop: Desktop) throws -> (elapsed: Double, bytes: Data) {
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
    if arguments.first == "json" {
        guard let response = try? JSONDecoder().decode(StructuredReply.self, from: bytes),
              response.matches(desktop) else { throw ProbeError.differentResult }
    } else if arguments.last == "-displayModeList" {
        let rows = String(decoding: bytes, as: UTF8.self).split(separator: "\n")
        var includesCurrent = false
        for (index, row) in rows.enumerated() {
            let fields = row.split(separator: " ")
            guard fields.count >= 4, Int(fields[0]) == index, fields[1] == "-" else { throw ProbeError.differentResult }
            if fields[2] == desktop.resolution { includesCurrent = true }
        }
        guard includesCurrent else { throw ProbeError.differentResult }
    } else if String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) != desktop.resolution {
        throw ProbeError.differentResult
    }
    return (elapsed, bytes)
}

func run() throws {
    let options = Array(CommandLine.arguments.dropFirst())
    let structured = options == ["--json"]
    let modes = options == ["--mode-list"] && baseline != nil
    let sameBuild = structured && baseline == nil
    guard modes || structured || options.isEmpty || options == ["--main-display"],
          sameBuild || commands[0] != commands[1] else {
        throw ProbeError.invalidArguments
    }
    let desktop = try Desktop()
    guard desktop.count == 1 || !options.isEmpty else { throw ProbeError.requiresSingleDisplay }
    let query = options.isEmpty ? ["get", "-resolution"] : ["get", "-displayWithMainStatus", modes ? "-displayModeList" : "-resolution"]
    let json = ["json", #"-request={"commands":["get"],"parameters":{"displayWithMainStatus":null,"resolution":null}}"#]
    let paths = sameBuild ? [commands[0], commands[0]] : commands
    let requests = [structured ? json : query, structured && !sameBuild ? json : query]
    let titles = sameBuild ? ["MacBento JSON", "MacBento text"] : names
    var firstReply: Data?
    var samples = [[Double](), [Double]()]
    for round in 0..<22 {
        for index in [round % 2, 1 - round % 2] {
            let sample = try request(paths[index], arguments: requests[index], desktop: desktop)
            // 同版比较只核对各自的返回值。两版对照时，计时后另行核对设备、状态和文本。
            if modes || (structured && !sameBuild) {
                if let firstReply {
                    guard sample.bytes == firstReply else { throw ProbeError.differentResult }
                } else { firstReply = sample.bytes }
            }
            if round >= 2 { samples[index].append(sample.elapsed) }
        }
    }
    guard try Desktop() == desktop else { throw ProbeError.displayChanged }
    if modes { print("两版模式列表完全一致 / Identical mode lists across both builds") }
    if structured && !sameBuild { print("两版 JSON 完全一致 / Identical JSON across both builds") }
    print("活动屏幕 / Active displays  \(desktop.count) · \(query.joined(separator: " "))")
    print("分辨率 / Resolution  \(desktop.resolution) · 20 runs each (ms)")
    for index in commands.indices {
        let values = samples[index].sorted()
        print(titles[index])
        print(String(format: "中位数 / Median %.2f   P95 %.2f   范围 / Range %.2f–%.2f",
                     (values[9] + values[10]) / 2, values[18], values[0], values[19]))
    }
}

do { try run() } catch {
    FileHandle.standardError.write(Data("无法对比 / Comparison unavailable  \(error)\n".utf8))
    exit(1)
}
