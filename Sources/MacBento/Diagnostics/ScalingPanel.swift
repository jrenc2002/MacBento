/**
 * [INPUT]: Workspace 提供活动桌面。ScalingEditor 分离已安装的核验报告与配置草稿。
 * [OUTPUT]: ScalingPanel 按宽度或放大率设定间隔。ScalingPreview 对照实际比例、像素和已可用模式。另行导出或授权应用。
 * [POS]: 前台或手动刷新只重新枚举桌面和文件，不触发工作区的设备联动。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI
import AppKit

struct ScalingPanel: View {
    @EnvironmentObject private var workspace: Workspace
    let display: DisplayInfo
    @State private var editor: ScalingEditor?

    var body: some View {
        Group {
            if let editor {
                ScalingForm(display: display, editor: editor, refresh: refresh)
            } else {
                ContentUnavailableView("无法核实面板型号", systemImage: "display.trianglebadge.exclamationmark",
                    description: Text("请选择独立显示的内建屏或直连实体屏。镜像、虚拟屏和第三方显示驱动不支持此配置。"))
            }
        }
        .onReceive(workspace.$screens) { update($0) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh()
        }
    }

    private func refresh() {
        guard editor?.busy != true else { return }
        update(DisplayCatalog.screens(includeModes: false))
    }

    private func update(_ screens: [DisplayInfo]) {
        guard let screen = screens.first(where: { $0.id == display.id && $0.uuid == display.uuid }),
              let (target, modes) = ScalingTarget.snapshot(screen, screens: screens) else {
            editor = nil
            return
        }
        if let editor, target == editor.target {
            editor.refresh(modes: modes)
        } else {
            editor = ScalingEditor(target: target, modes: modes)
        }
    }
}

private struct ScalingForm: View {
    let display: DisplayInfo
    @ObservedObject var editor: ScalingEditor
    let refresh: () -> Void
    @State private var preview = false
    @State private var inspecting = false

    private var target: ScalingTarget { editor.target }
    private var draft: Binding<ScalingPlan> { editor.editing }
    private var affected: String {
        let names = target.matchingNames
        let scope = "配置影响所有相同厂商和产品编号的屏幕，包括今后接入的屏幕。"
        return names.isEmpty ? scope : scope + "当前还包括 " + names.joined(separator: "、") + "。"
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: display.symbol).font(.title).foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(display.name).font(.headline)
                        Text("原生尺寸  " + (target.native?.label ?? "未知")).foregroundStyle(.secondary)
                    }
                    Spacer()
                    status
                    Button("刷新", systemImage: "arrow.clockwise", action: refresh)
                        .labelStyle(.iconOnly).buttonStyle(.borderless)
                        .help("重新核对已安装文件和当前可用模式，保留草稿")
                }
                TextField("显示名称", text: draft.name, prompt: Text("保留默认名称"))
                    .multilineTextAlignment(.trailing)
            } footer: { Text(affected) }
            if let audit = editor.audit { installed(audit) }
            automatic
            custom
            Section("系统配置") {
                Text(target.model.installURL.path).font(.caption.monospaced()).textSelection(.enabled)
                if editor.canRemove {
                    Button("移除配置…", role: .destructive) { editor.confirm(removing: true) }
                }
                Text("应用和移除都需要管理员授权。重启 Mac 后请重新核对可用模式。")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .safeAreaInset(edge: .bottom, spacing: 0) { actions }
        .disabled(editor.busy)
        .sheet(isPresented: $preview) {
            if let result = editor.result {
                ScalingPreview(sizes: result.sizes, availability: editor.available,
                               reference: editor.plan.flexible ? editor.plan.panelSize(native: target.native)?.width : nil)
            }
        }
        .sheet(isPresented: $inspecting) { ScalingAuditSheet(editor: editor) }
        .alert(item: $editor.request) { request in
            let removal = request.plan == nil
            let replacing = editor.state.installed && !removal
            let title = removal ? "移除该型号的配置？" : (replacing ? "替换该型号的已有配置？" : "应用该型号的配置？")
            let detail = removal ? "移除 MacBento 写入的文件，保留本地草稿。" :
                (replacing ? "将整份替换已安装的配置，原有 \(editor.audit?.rows.count ?? 0) 个尺寸不会自动保留。" : "") +
                "当前草稿包含 \(request.count) 个尺寸。"
            let action = { Task { await editor.apply(request, display: display) } }
            return Alert(title: Text(title),
                         message: Text("\(affected)\n\(detail)\n需要管理员授权。重启 Mac 后可核对实际生效的模式。"),
                         primaryButton: removal ? .destructive(Text("移除")) { _ = action() } :
                            .default(Text("应用")) { _ = action() },
                         secondaryButton: .cancel(Text("取消")))
        }
    }

    private func installed(_ audit: ScalingAudit) -> some View {
        Section {
            if let name = audit.name { LabeledContent("已安装名称", value: name) }
            if !audit.rows.isEmpty {
                LabeledContent("当前可用") {
                    HStack {
                        Text("HiDPI \(audit.highCount) · 标准 \(audit.standardCount)")
                        Button("逐项核对…") { inspecting = true }
                    }
                }
                if audit.missingCount > 0 {
                    Label("系统尚未提供 \(audit.missingCount) 个请求的模式", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            }
            if audit.readOnly {
                let count = audit.unknownCount
                Text(count > 0 ? "有 \(count) 个未识别条目。保留原文件，仅可预览或导出草稿。" :
                        "文件包含无法识别的配置。保留原文件，仅可预览或导出草稿。")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("已安装的配置")
        } footer: {
            Text("核对以磁盘文件为准。系统已有的模式也会计入，无法据此判定配置已生效。")
        }
    }

    @ViewBuilder private var status: some View {
        switch editor.state {
        case .absent: Label("未安装配置", systemImage: "doc").foregroundStyle(.secondary)
        case .managed: Label("已安装配置", systemImage: "checkmark.circle").foregroundStyle(.green)
        case .conflict: Label("保留已有文件", systemImage: "lock").foregroundStyle(.orange)
        }
    }

    private var automatic: some View {
        Section {
            Toggle("自动生成缩放尺寸", isOn: draft.flexible).toggleStyle(.switch)
            if editor.plan.flexible {
                dimensions("面板比例依据", row: draft.panel, width: target.native.map { String($0.width) } ?? "宽",
                           height: target.native.map { String($0.height) } ?? "高")
                dimensions("最小桌面", row: draft.minimum)
                dimensions("最大桌面", row: draft.maximum)
                Picker("生成间隔", selection: draft.magnificationStep) {
                    Text("固定宽度").tag(Int?.none)
                    ForEach(ScalingPlan.magnificationSteps, id: \.self) { step in
                        Text("放大率 \(step)%").tag(Optional(step))
                    }
                }.pickerStyle(.segmented)
                if editor.plan.magnificationStep == nil {
                    Picker("宽度步长", selection: draft.step) {
                        ForEach([1, 16, 32, 64, 128], id: \.self) { Text("\($0) 像素").tag($0) }
                    }.pickerStyle(.segmented)
                }
            }
            Toggle("同时生成标准分辨率", isOn: draft.includeStandard).toggleStyle(.switch)
        } header: { Text("HiDPI 缩放") } footer: {
            if editor.plan.flexible {
                if editor.plan.magnificationStep != nil {
                    Text("面板宽度对应 100%。放大率越高，文字越大。桌面宽度取整，重复档位合并。边界留空或填 0 使用默认值。")
                } else {
                    Text("默认按原生比例生成，宽度从面板的三分之一到全宽。边界留空或填 0 使用默认值。")
                }
            }
        }
    }

    private var custom: some View {
        Section("自定尺寸") {
            ForEach(draft.custom) { row in
                let id = row.wrappedValue.id
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        dimensions("桌面尺寸", row: row, width: "宽", height: "高")
                        if let size = row.wrappedValue.size {
                            let duplicate = editor.result?.repeated.contains(size) == true
                            Text((duplicate ? "重复，已合并 · " : "") + editor.available.status(size))
                                .font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text("请填写有效的宽度和高度").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Button("删除尺寸", systemImage: "minus.circle", role: .destructive) {
                        draft.wrappedValue.custom.removeAll { $0.id == id }
                    }.labelStyle(.iconOnly).buttonStyle(.borderless)
                }
            }
            Button("添加尺寸", systemImage: "plus") { draft.wrappedValue.custom.append(.init()) }
                .disabled(editor.plan.custom.count >= ScalingPlan.limit)
        }
    }

    private func dimensions(_ title: String, row: Binding<ScalingPlan.Row>,
                            width: String = "自动", height: String = "自动") -> some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                TextField("宽度", text: row.width, prompt: Text(width)).frame(width: 84)
                Text("×").foregroundStyle(.secondary)
                TextField("高度", text: row.height, prompt: Text(height)).frame(width: 84)
            }.textFieldStyle(.roundedBorder).labelsHidden().multilineTextAlignment(.trailing)
        }
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 9) {
            Divider()
            Text(editor.message ?? editor.guidance).font(.callout).foregroundStyle(.secondary)
            HStack {
                if editor.busy { ProgressView().controlSize(.small) }
                Button("撤销编辑") { editor.edit(nil) }.disabled(editor.plan == editor.baseline)
                Spacer()
                let count = editor.result?.sizes.count ?? 0
                Button("预览 \(count) 个尺寸…") { preview = true }.disabled(count == 0)
                Button("导出…", action: export).disabled(editor.result == nil)
                Button("应用…") { editor.confirm(removing: false) }
                    .buttonStyle(.borderedProminent).disabled(!editor.canInstall)
            }
        }.padding(.horizontal, 20).padding(.bottom, 16).background(.bar)
    }

    private func export() {
        guard let result = editor.result else { return }
        let save = NSSavePanel()
        save.nameFieldStringValue = target.model.fileName + ".plist"
        guard save.runModal() == .OK, let url = save.url else { return }
        do {
            try result.data.write(to: url, options: .atomic)
            editor.message = "已导出 \(url.lastPathComponent)。系统配置未改变。"
        } catch { editor.message = error.localizedDescription }
    }
}

struct ScalingPreview: View {
    @Environment(\.dismiss) private var dismiss
    let sizes: [DisplayOverride.Size]
    let availability: ScalingAvailability
    let reference: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("缩放预览").font(.title2.bold())
            Text("已合并重复尺寸。最右列显示当前系统实际提供的模式。").foregroundStyle(.secondary)
            HStack {
                Text("桌面尺寸").frame(width: 148, alignment: .leading)
                Text("HiDPI 渲染尺寸").frame(width: 165, alignment: .leading)
                if reference != nil { Text("放大率").frame(width: 84, alignment: .leading) }
                Text("当前可用")
            }.font(.headline).padding(.horizontal, 14)
            List(sizes, id: \.self) { size in
                HStack {
                    Text(size.label).frame(width: 148, alignment: .leading)
                    Text("\(size.width * 2, format: .number.grouping(.never)) × \(size.height * 2, format: .number.grouping(.never))")
                        .frame(width: 165, alignment: .leading)
                    if let reference {
                        Text((Double(reference) / Double(size.width)).formatted(.percent.precision(.fractionLength(0...1))))
                            .frame(width: 84, alignment: .leading)
                    }
                    Text(availability.status(size)).foregroundStyle(.secondary)
                }.monospacedDigit()
            }.listStyle(.bordered(alternatesRowBackgrounds: true))
            HStack {
                Text("共 \(sizes.count) 个尺寸").foregroundStyle(.secondary)
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: reference == nil ? 540 : 632, height: 450)
    }
}
