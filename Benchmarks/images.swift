/**
 * [INPUT]: 仓库自带的排列页示例图、正式图片转换代码和 Darwin 进程记账信息。
 * [OUTPUT]: 在独立进程中比较转换一张或连续二十张时的记账内存峰值、结束后读数和耗时。
 * [POS]: 仅测文件导出，不启动应用。每次只在专用临时目录写副本，结束后删除。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Darwin
import Foundation

@main
@MainActor
enum ImageExportProbe {
    private enum Failure: Error { case arguments, memory, results }

    static func main() async {
        do {
            try await measure()
        } catch {
            FileHandle.standardError.write(Data("导出测量失败 / Export probe failed \(error)\n".utf8))
            exit(1)
        }
    }

    private static func reading() throws -> rusage_info_v4 {
        var info = rusage_info_v4()
        let status = withUnsafeMutablePointer(to: &info) {
            proc_pid_rusage(getpid(), RUSAGE_INFO_V4,
                            UnsafeMutableRawPointer($0).assumingMemoryBound(to: rusage_info_t?.self))
        }
        guard status == 0, info.ri_phys_footprint > 0, info.ri_lifetime_max_phys_footprint > 0
        else { throw Failure.memory }
        return info
    }

    private static func measure() async throws {
        guard CommandLine.arguments.count == 2, let count = Int(CommandLine.arguments[1]), [1, 20].contains(count)
        else { throw Failure.arguments }
        let source = URL(fileURLWithPath: "Packaging/Arrangement.png")
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent("MacBento-export-\(UUID().uuidString)")
        try manager.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: root) }
        let output = root.appendingPathComponent("out")
        try manager.createDirectory(at: output, withIntermediateDirectories: false)
        // 先准备独立文件，使解码阶段不能复用同一路径。准备时间不计入导出。
        let files = try (1...count).map { number in
            let url = root.appendingPathComponent("\(number).png")
            try manager.copyItem(at: source, to: url)
            return url
        }
        let options = ImageExport(format: .jpeg, longestSide: 960, quality: 0.85)
        var completed = 0
        var sizes = Set<Int64>()
        let start = try reading()
        let begin = DispatchTime.now().uptimeNanoseconds
        try await ImageExportBatch().run(files, into: output, options: options) { item in
            if case let .saved(_, _, after) = item {
                completed += 1
                sizes.insert(after)
            }
        }
        let elapsed = DispatchTime.now().uptimeNanoseconds - begin
        guard completed == count, sizes.count == 1, let size = sizes.first, size > 0,
              try manager.contentsOfDirectory(atPath: output.path).count == count else { throw Failure.results }
        try await Task.sleep(for: .milliseconds(500))
        let end = try reading()
        func mib(_ bytes: UInt64) -> String { String(format: "%.3f", Double(bytes) / 1_048_576) }
        // 生命周期峰值同时包含运行时启动、文件准备和系统编码器的开销。
        print("图片数 / Files | 导出前 / Before MiB | 进程峰值 / Peak MiB | 结束后 / After MiB | 耗时 / Total ms | 单张字节 / Bytes each")
        print(count, mib(start.ri_phys_footprint), mib(end.ri_lifetime_max_phys_footprint),
              mib(end.ri_phys_footprint), String(format: "%.2f", Double(elapsed) / 1e6), size, separator: " | ")
    }
}
