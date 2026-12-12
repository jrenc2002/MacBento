/**
 * [INPUT]: ImageExportPanel 提供用户选择的文件、输出目录和转换参数。PinnedImage 只读本地普通文件。
 * [OUTPUT]: ImageExportBatch 串行导出，每个文件回报一次成功字节数或失败原因。
 * [POS]: Images 的文件边界。全批次共用用户选择的目录句柄。临时文件编码成功后独占改名，取消只清理未发布的文件。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

actor ImageExportBatch {
    enum Result: Sendable {
        case saved(name: String, before: Int64, after: Int64)
        case failed(name: String, reason: String)
    }

    func run(_ files: [URL], into folder: URL, options: ImageExport,
             progress: @MainActor (Result) -> Void) async throws {
        try Task.checkCancellation()
        guard folder.isFileURL, (folder.host ?? "").isEmpty else { throw ImageExportError.folder }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        guard let values = try? folder.resourceValues(forKeys: [.volumeIsLocalKey, .isDirectoryKey]),
              values.volumeIsLocal == true, values.isDirectory == true else { throw ImageExportError.folder }
        let directory = open(folder.path, O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW)
        guard directory >= 0 else { throw ImageExportError.folder }
        defer { close(directory) }

        for file in files {
            try Task.checkCancellation()
            do {
                let result = try autoreleasepool { try export(file, directory: directory, options: options) }
                await progress(result)
            } catch {
                try Task.checkCancellation()
                await progress(.failed(name: file.lastPathComponent, reason: error.localizedDescription))
            }
        }
    }

    private func export(_ file: URL, directory: Int32, options: ImageExport) throws -> Result {
        let (image, before) = try autoreleasepool {
            let data = try PinnedImage(file).readData()
            return (try options.raster(data), Int64(data.count))
        }
        try Task.checkCancellation()
        let temporary = ".MacBento-\(UUID().uuidString)"
        let fd = openat(directory, temporary, O_WRONLY | O_CLOEXEC | O_EXCL | O_CREAT, mode_t(0o600))
        guard fd >= 0 else { throw ImageExportError.write }
        var published = false
        defer { if !published { unlinkat(directory, temporary, 0) } }
        let writer = ImageOutput(fd: fd)
        try writer.encode(image, options: options)

        // 在同一目录内发布。即使另一个程序同时创建同名文件，也不能覆盖它。
        let base = file.deletingPathExtension().lastPathComponent
        let ext = options.format.type.preferredFilenameExtension ?? options.format.rawValue.lowercased()
        var number = 1
        while true {
            try Task.checkCancellation()
            let name = number == 1 ? "\(base).\(ext)" : "\(base) \(number).\(ext)"
            if renameatx_np(directory, temporary, directory, name, UInt32(RENAME_EXCL)) == 0 {
                published = true
                return .saved(name: name, before: before, after: writer.count)
            }
            guard errno == EEXIST else { throw ImageExportError.write }
            number += 1
        }
    }
}

// MARK: - Image I/O 直接写入临时文件，避免再持有整张编码后的图片。
private final class ImageOutput {
    private let file: FileHandle
    private var failed = false
    private(set) var count: Int64 = 0

    init(fd: Int32) {
        file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    func encode(_ image: CGImage, options: ImageExport) throws {
        var callbacks = CGDataConsumerCallbacks(putBytes: { info, bytes, size in
            guard let info else { return 0 }
            return Unmanaged<ImageOutput>.fromOpaque(info).takeUnretainedValue().append(bytes, size: size)
        }, releaseConsumer: nil)
        // 接收器不离开本次同步编码。完成写入后再关闭句柄并检查延迟的文件错误。
        guard let consumer = CGDataConsumer(info: Unmanaged.passUnretained(self).toOpaque(), cbks: &callbacks) else {
            throw ImageExportError.encode
        }
        do {
            try options.write(image, to: consumer)
            try file.close()
        } catch {
            if failed { throw ImageExportError.write }
            throw error
        }
        guard !failed, count > 0 else { throw ImageExportError.write }
    }

    private func append(_ bytes: UnsafeRawPointer, size: Int) -> Int {
        var sent = 0
        while !failed, sent < size {
            let written = Darwin.write(file.fileDescriptor, bytes.advanced(by: sent), size - sent)
            if written < 0 && errno == EINTR { continue }
            guard written > 0 else { failed = true; break }
            sent += written
        }
        count += Int64(sent)
        return sent
    }
}
