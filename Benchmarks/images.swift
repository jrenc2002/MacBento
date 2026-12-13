/**
 * [INPUT]: 仓库自带的排列页示例图、正式图片转换与取色代码和 Darwin 进程记账信息。
 * [OUTPUT]: 在独立进程中比较导出或取色一张和连续二十张时的记账内存峰值、结束后读数和耗时。
 * [POS]: 只验证串行任务，不启动界面。每次只在专用临时目录写副本，结束后删除。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Darwin
import Foundation

@main
@MainActor
enum ImageProbe {
    private enum Failure: Error { case arguments, memory, results }

    static func main() async {
        do {
            try await measure()
        } catch {
            FileHandle.standardError.write(Data("图片测量失败 / Image probe failed \(error)\n".utf8))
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
        let args = CommandLine.arguments.dropFirst()
        let palette = args.last == "--palette"
        guard args.count == (palette ? 2 : 1), let first = args.first, let count = Int(first), [1, 20].contains(count)
        else { throw Failure.arguments }
        let source = URL(fileURLWithPath: "Packaging/Arrangement.png")
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent("MacBento-export-\(UUID().uuidString)")
        try manager.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: root) }
        let output = root.appendingPathComponent("out")
        try manager.createDirectory(at: output, withIntermediateDirectories: false)
        // 先准备独立文件，使解码阶段不能复用同一路径。准备时间不计入任务。
        let files = try (1...count).map { number in
            let url = root.appendingPathComponent("\(number).png")
            try manager.copyItem(at: source, to: url)
            return url
        }
        let start = try reading()
        let result: Int64, elapsed: UInt64
        if palette {
            let begin = DispatchTime.now().uptimeNanoseconds
            result = try await sample(files)
            elapsed = DispatchTime.now().uptimeNanoseconds - begin
        } else {
            (result, elapsed) = try await export(files, into: output)
        }
        try await Task.sleep(for: .milliseconds(500))
        let end = try reading()
        func mib(_ bytes: UInt64) -> String { String(format: "%.3f", Double(bytes) / 1_048_576) }
        // 生命周期峰值同时包含运行时启动、文件准备和系统编解码器的开销。
        let column = palette ? "每张主色数 / Colors each" : "单张字节 / Bytes each"
        print("图片数 / Files | 开始前 / Before MiB | 进程峰值 / Peak MiB | 结束后 / After MiB | 耗时 / Total ms | \(column)")
        print(count, mib(start.ri_phys_footprint), mib(end.ri_lifetime_max_phys_footprint),
              mib(end.ri_phys_footprint), String(format: "%.2f", Double(elapsed) / 1e6), result, separator: " | ")
    }

    private static func export(_ files: [URL], into output: URL) async throws -> (Int64, UInt64) {
        let options = ImageExport(format: .jpeg, longestSide: 960, quality: 0.85)
        var completed = 0
        var sizes = Set<Int64>()
        let begin = DispatchTime.now().uptimeNanoseconds
        try await ImageExportBatch().run(files, into: output, options: options) { item in
            if case let .saved(_, _, after) = item {
                completed += 1
                sizes.insert(after)
            }
        }
        let elapsed = DispatchTime.now().uptimeNanoseconds - begin
        guard completed == files.count, sizes.count == 1, let size = sizes.first, size > 0,
              try FileManager.default.contentsOfDirectory(atPath: output.path).count == files.count else { throw Failure.results }
        return (size, elapsed)
    }

    // MARK: - 每轮只保留五种色值作比较。预览在下一张开始前离开当前作用域。
    private static func sample(_ files: [URL]) async throws -> Int64 {
        var colors: [PixelColor]?
        for url in files {
            let frame = try await ImagePaletteReader.shared.read(PinnedImage(url))
            guard frame.image.width == 1316, frame.image.height == 1436, frame.suggestions.count == 5,
                  frame.sample(frame.center) != nil else { throw Failure.results }
            if let colors, colors != frame.suggestions { throw Failure.results }
            colors = frame.suggestions
        }
        guard let colors else { throw Failure.results }
        return Int64(colors.count)
    }
}
