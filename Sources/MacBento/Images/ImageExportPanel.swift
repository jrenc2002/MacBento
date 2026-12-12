/**
 * [INPUT]: 用户选择本地图片、输出格式、缩放上限和导出目录。ImageExportBatch 按完成顺序报告结果。
 * [OUTPUT]: ImageExportPanel 提供多选、进度、取消和逐图结果。只对成功的图片比较字节数。
 * [POS]: Images 的入口。页面独占批次，离开后取消未完成的任务并清空文件记录。不保存路径或访问剪贴板。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct ImageExportPanel: View {
    @State private var formats: [ImageExport.Format] = []
    @State private var options = ImageExport()
    @State private var resize = false
    @State private var side = "1920"
    @State private var files: [URL] = []
    @State private var details = false
    @State private var task: Task<Void, Never>?
    @State private var runID: UUID?
    @State private var summary = ImageExportSummary()
    @State private var error: String?

    private var valid: Bool {
        !files.isEmpty && formats.contains(options.format) && (!resize || (Int(side) ?? 0) > 0)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Label("图片转换", systemImage: "photo.on.rectangle").font(.headline)
                Spacer()
                Button("清空") { clear() }.disabled(files.isEmpty || task != nil)
                Button("选择图片…") { chooseFiles() }.disabled(task != nil)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .toolSurface(radius: 17)
            .padding(.horizontal, 20).padding(.top, 16)

            Form {
                Section {
                    if files.isEmpty {
                        Label("可多选 PNG、JPEG、TIFF 或 HEIC。", systemImage: "photo.stack")
                    } else {
                        DisclosureGroup(isExpanded: $details) {
                            ForEach(files.indices, id: \.self) { i in
                                fileRow(i)
                            }
                        } label: {
                            Text(files.count == 1 ? files[0].lastPathComponent : "已选 \(files.count) 张图片")
                                .lineLimit(1).truncationMode(.middle)
                        }
                    }
                    Text("仅支持单张静态图片。每张上限为 64 MiB 和 3600 万像素。")
                        .font(.callout).foregroundStyle(.secondary)
                }

                Section("导出选项") {
                    Picker("格式", selection: $options.format) {
                        ForEach(formats, id: \.self) { format in Text(format.rawValue).tag(format) }
                    }.pickerStyle(.segmented)
                    if options.format != .png {
                        LabeledContent("压缩质量") {
                            Slider(value: $options.quality, in: 0...1, step: 0.01)
                                .accessibilityLabel("压缩质量")
                            Text(options.quality.formatted(.percent.precision(.fractionLength(0))))
                                .monospacedDigit().frame(width: 48, alignment: .trailing)
                        }
                    }
                    HStack {
                        Toggle("限制最长边", isOn: $resize).toggleStyle(.checkbox)
                        Spacer()
                        if resize {
                            TextField("像素", text: $side)
                                .labelsHidden().frame(width: 78).multilineTextAlignment(.trailing)
                                .accessibilityLabel("最长边像素")
                            Text("像素").foregroundStyle(.secondary)
                        } else {
                            Text("保留尺寸").foregroundStyle(.secondary)
                        }
                    }
                    if resize {
                        if (Int(side) ?? 0) <= 0 {
                            Text("请输入正整数。").foregroundStyle(.orange)
                        } else {
                            Text("按比例缩小。小于上限的图片保留原尺寸。").foregroundStyle(.secondary)
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(options.format == .png ? "PNG 保留透明背景。" : "透明区域将合成到白色背景。")
                        Text("统一转为 8 位 sRGB，广色域和 HDR 画面会有变化。")
                        Text("不复制原图的定位、拍摄信息和其他附加数据。")
                    }.font(.callout).foregroundStyle(.secondary)
                }.disabled(task != nil)

                Section {
                    HStack {
                        Text("重名时自动加序号，保留原文件。").foregroundStyle(.secondary)
                        Spacer()
                        if let task {
                            Button(task.isCancelled ? "正在取消…" : "取消导出") { task.cancel() }
                                .disabled(task.isCancelled)
                        } else {
                            Button("选择文件夹并导出…") { export() }
                                .buttonStyle(.borderedProminent).disabled(!valid)
                        }
                    }
                    if let error {
                        Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                    if task != nil || summary.folder != nil {
                        results
                    }
                }
            }.formStyle(.grouped)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            formats = ImageExport.Format.available()
            if let first = formats.first, !formats.contains(options.format) { options.format = first }
        }
        .onDisappear { clear() }
    }

    private func fileRow(_ index: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(files[index].lastPathComponent).lineLimit(1).truncationMode(.middle)
            if summary.results.indices.contains(index) {
                switch summary.results[index] {
                case let .saved(name, _, size):
                    Label("\(name) · \(ImageExportSummary.size(size))", systemImage: "checkmark.circle")
                        .font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                case let .failed(_, reason):
                    Label(reason, systemImage: "exclamationmark.triangle")
                        .font(.callout).foregroundStyle(.orange)
                }
            }
        }
    }

    @ViewBuilder private var results: some View {
        if task != nil {
            ProgressView(value: Double(summary.results.count), total: Double(files.count)) {
                Text("正在导出 · \(summary.results.count) / \(files.count)")
            }
        }
        HStack {
            Text("\(summary.cancelled ? "已取消 · " : "")已导出 \(summary.saved) 张")
            if summary.failed > 0 {
                Button("查看 \(summary.failed) 张失败记录") { details = true }
            }
            Spacer()
            if let folder = summary.folder {
                Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
                    .help(folder.path)
            }
        }
        if summary.saved > 0 {
            LabeledContent("已导出的图片") {
                Text("\(ImageExportSummary.size(summary.before)) → \(ImageExportSummary.size(summary.after))")
                    .monospacedDigit()
            }
        }
    }

    private func chooseFiles() {
        let picker = NSOpenPanel()
        picker.allowsMultipleSelection = true
        picker.allowedContentTypes = PinnedImage.formats
        picker.canChooseDirectories = false
        guard picker.runModal() == .OK, !picker.urls.isEmpty else { return }
        clear()
        files = picker.urls
    }

    private func export() {
        guard task == nil, valid else { return }
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.canCreateDirectories = true
        picker.prompt = "导出副本"
        guard picker.runModal() == .OK, let folder = picker.url else { return }
        let settings = ImageExport(format: options.format, longestSide: resize ? Int(side) : nil,
                                   quality: options.quality)
        let id = UUID()
        runID = id
        error = nil
        details = false
        summary = ImageExportSummary(folder: folder)
        task = Task(priority: .utility) {
            do {
                try await ImageExportBatch().run(files, into: folder, options: settings) { result in
                    guard runID == id else { return }
                    summary.record(result)
                }
            } catch {
                if runID == id, !Task.isCancelled {
                    self.error = error.localizedDescription
                    summary.folder = nil
                }
            }
            guard runID == id else { return }
            summary.cancelled = Task.isCancelled
            runID = nil
            task = nil
        }
    }

    private func clear() {
        task?.cancel()
        task = nil
        runID = nil
        files = []
        summary = ImageExportSummary()
        details = false
        error = nil
    }
}

struct ImageExportSummary {
    var folder: URL?
    var cancelled = false
    private(set) var results: [ImageExportBatch.Result] = []
    private(set) var saved = 0
    private(set) var before: Int64 = 0
    private(set) var after: Int64 = 0
    var failed: Int { results.count - saved }

    mutating func record(_ result: ImageExportBatch.Result) {
        results.append(result)
        if case let .saved(_, input, output) = result {
            saved += 1
            before += input
            after += output
        }
    }

    static func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
