/**
 * [INPUT]: 使用 DisplayMode 显示当前输出，通过 DisplayHardware 读取外接屏 EDID。
 * [OUTPUT]: DiagnosticsPanel 展示本机与导入文件的诊断结果，提供二进制、报告和覆盖文件导出。
 * [POS]: Diagnostics 的交互入口。每台显示器独立持有文件选择与待导出尺寸。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI
import AppKit

struct DiagnosticsPanel: View {
    let displayID: CGDirectDisplayID

    var body: some View {
        DiagnosticForm(displayID: displayID).id(displayID)
    }
}

private struct DiagnosticForm: View {
    let displayID: CGDirectDisplayID
    @State private var hardware: EDIDRecord?
    @State private var readFailure: String?
    @State private var imported: (name: String, record: EDIDRecord)?
    @State private var refresh = 0
    @State private var failure: String?
    @State private var expanded = false
    @State private var includeEDID = false
    @State private var sizes = [DisplayOverride.Size]()
    @State private var width = ""
    @State private var height = ""

    private var record: EDIDRecord? { imported?.record ?? hardware }
    private var sourceName: String { imported?.name ?? "当前显示器" }
    private var target: DisplayOverride {
        DisplayOverride(vendor: CGDisplayVendorNumber(displayID), product: CGDisplayModelNumber(displayID))
    }
    private var newSize: DisplayOverride.Size? {
        guard let x = Int(width), let y = Int(height),
              let size = DisplayOverride.Size(width: x, height: y), !sizes.contains(size) else { return nil }
        return size
    }

    var body: some View {
        Form {
            Section("当前输出") {
                fields(output)
                Button("导出诊断报告…") {
                    save(Data(report.utf8), as: "Display-Report.txt")
                }
            }
            Section("显示器识别数据（EDID）") {
                HStack {
                    Button("导入文件…", action: open)
                    Button(imported == nil ? "重新读取" : "返回当前显示器") {
                        imported = nil
                        includeEDID = false
                        refresh += 1
                    }
                    Spacer()
                    if let record {
                        Button("导出原始数据…") { save(record.data, as: "EDID.bin") }
                    }
                }
                if let record {
                    LabeledContent("来源", value: sourceName)
                    fields(record.fields)
                    DisclosureGroup("十六进制数据", isExpanded: $expanded) {
                        if expanded {
                            ScrollView([.vertical, .horizontal]) {
                                Text(record.hexDump).font(.system(.caption, design: .monospaced)).fixedSize()
                            }
                            .frame(maxWidth: .infinity, idealHeight: 160, maxHeight: 220)
                        }
                    }
                } else if let readFailure {
                    Label(readFailure, systemImage: "info.circle").foregroundStyle(.secondary)
                } else {
                    ProgressView("正在读取显示器…").controlSize(.small)
                }
            }
            overrideEditor
        }
        .formStyle(.grouped)
        .textSelection(.enabled)
        .task(id: refresh) { await read() }
        .alert("文件操作失败", isPresented: Binding(
            get: { failure != nil }, set: { if !$0 { failure = nil } }
        )) {
            Button("好") { failure = nil }
        } message: {
            Text(failure ?? "")
        }
    }

    // MARK: - 文件预览与输出信息

    private var output: [(String, String)] {
        var rows = [("系统显示编号", String(displayID))]
        guard let native = CGDisplayCopyDisplayMode(displayID) else {
            return rows + [("状态", "无法读取当前模式")]
        }
        let mode = DisplayMode(native)
        rows += [
            ("厂商与产品编号", String(format: "0x%04X · 0x%04X", target.vendor, target.product)),
            ("显示分辨率", mode.title),
            ("渲染像素", mode.pixels),
            ("刷新率", mode.rate),
            ("旋转角度", "\(Int(CGDisplayRotation(displayID)))°")
        ]
        return rows
    }

    private func fields(_ values: [(String, String)]) -> some View {
        ForEach(values, id: \.0) { key, value in
            LabeledContent(key, value: value)
        }
    }

    private var report: String {
        var lines = ["OpenBetterDisplay", ProcessInfo.processInfo.operatingSystemVersionString, "", "当前输出"]
        lines += output.map { "\($0.0)\t\($0.1)" }
        lines += ["", "EDID · " + sourceName]
        if let record {
            lines += record.fields.map { "\($0.0)\t\($0.1)" }
            lines += ["", record.hexDump]
        } else {
            lines.append(readFailure ?? "尚未读取")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: - 覆盖文件

    private var overrideEditor: some View {
        Section {
            HStack {
                TextField("宽", text: $width).frame(width: 88)
                Text("×")
                TextField("高", text: $height).frame(width: 88)
                Button("添加") {
                    guard let newSize else { return }
                    sizes.append(newSize)
                    width = ""
                    height = ""
                }
                .disabled(newSize == nil)
                Spacer()
            }
            ForEach(sizes, id: \.self) { size in
                HStack {
                    Text("\(String(size.width)) × \(String(size.height))  HiDPI")
                    Spacer()
                    Button("移除", systemImage: "minus.circle") {
                        sizes.removeAll { $0 == size }
                    }
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
                }
            }
            if let record {
                if let problem = validationError(record) {
                    Text(problem).foregroundStyle(.secondary)
                } else {
                    Toggle("包含来自「\(sourceName)」的 EDID", isOn: $includeEDID)
                }
            }
            Button("导出覆盖文件…") {
                do {
                    let payload = try target.encode(record: includeEDID ? record : nil, sizes: sizes)
                    save(payload, as: String(format: "DisplayProductID-%x.plist", target.product))
                } catch {
                    failure = error.localizedDescription
                }
            }
            .disabled(sizes.isEmpty && !includeEDID)
        } header: {
            Text("自定义 HiDPI")
        } footer: {
            Text("填写桌面显示尺寸。文件按两倍宽高生成渲染尺寸。仅导出配置，不会安装或更改屏幕。")
        }
    }

    private func validationError(_ record: EDIDRecord) -> String? {
        do {
            try target.validate(record)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    // MARK: - 读取与保存

    private func read() async {
        hardware = nil
        readFailure = nil
        if CGDisplayIsBuiltin(displayID) != 0 {
            readFailure = "内建屏幕不提供外接屏读取通道。可导入二进制文件。"
            return
        }
        do {
            let bytes = try await DisplayHardware.edid(for: displayID)
            guard !Task.isCancelled else { return }
            hardware = try EDIDRecord(bytes)
        } catch {
            guard !Task.isCancelled else { return }
            readFailure = error.localizedDescription
        }
    }

    private func open() {
        let panel = NSOpenPanel()
        panel.message = "选择 EDID 二进制文件"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            let bytes = try file.read(upToCount: EDIDRecord.maximumSize + 1) ?? Data()
            imported = (url.lastPathComponent, try EDIDRecord(bytes))
            includeEDID = false
        } catch {
            failure = error.localizedDescription
        }
    }

    private func save(_ data: Data, as name: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            failure = error.localizedDescription
        }
    }
}
