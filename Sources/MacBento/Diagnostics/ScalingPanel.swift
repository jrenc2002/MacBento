/**
 * [INPUT]: Workspace 发布活动桌面。ScalingEditor 提供配置草稿、已核验的预览和待确认请求。
 * [OUTPUT]: ScalingPanel 展示原生尺寸、范围、逐项预览与已安装状态。支持独立导出和授权应用。
 * [POS]: 只在打开灵活缩放时探测驱动。实际可用模式取自显示快照，预览不切换桌面。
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
                ScalingForm(display: display, editor: editor)
            } else {
                ContentUnavailableView("无法核实面板型号", systemImage: "display.trianglebadge.exclamationmark",
                    description: Text("请选择独立显示的内建屏或直连实体屏。镜像、虚拟屏和第三方显示驱动不支持此配置。"))
            }
        }
        .onReceive(workspace.$screens) { screens in
            let target = ScalingTarget.inspect(display, screens: screens)
            if target != editor?.target { editor = target.map { ScalingEditor(target: $0) } }
        }
    }
}

private struct ScalingForm: View {
    let display: DisplayInfo
    @ObservedObject var editor: ScalingEditor
    @State private var preview = false

    private var target: ScalingTarget { editor.target }
    private var draft: Binding<ScalingPlan> { editor.editing }
    private var affected: String {
        let names = target.matchingNames
        return names.isEmpty ? "此配置对所有相同厂商和产品编号的屏幕生效。" :
            "此配置影响所有同型号屏幕。当前还包括 " + names.joined(separator: "、") + "。"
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
                }
                TextField("显示名称", text: draft.name, prompt: Text("保留默认名称"))
                    .multilineTextAlignment(.trailing)
            } footer: { Text(affected) }
            automatic
            custom
            Section("系统配置") {
                Text(target.model.installURL.path).font(.caption.monospaced()).textSelection(.enabled)
                if editor.state.installed {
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
                ScalingPreview(sizes: result.sizes,
                               availability: ScalingAvailability(modes: display.modes, rotated: target.rotated))
            }
        }
        .alert(item: $editor.request) { request in
            let removal = request.plan == nil
            let title = removal ? "移除该型号的配置？" : "应用该型号的配置？"
            let detail = removal ? "移除 MacBento 写入的文件，保留本地草稿。" :
                "按当前草稿写入完整配置，包含 \(request.count) 个尺寸。"
            let action = { Task { await editor.apply(request, display: display) } }
            return Alert(title: Text(title),
                         message: Text("\(affected)\n\(detail)\n需要管理员授权。重启 Mac 后可核对实际生效的模式。"),
                         primaryButton: removal ? .destructive(Text("移除")) { _ = action() } :
                            .default(Text("应用")) { _ = action() },
                         secondaryButton: .cancel(Text("取消")))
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
                Picker("宽度步长", selection: draft.step) {
                    ForEach([16, 32, 64, 128], id: \.self) { Text("\($0) 像素").tag($0) }
                }.pickerStyle(.segmented).frame(maxWidth: .infinity, alignment: .trailing)
            }
            Toggle("同时生成标准分辨率", isOn: draft.includeStandard).toggleStyle(.switch)
        } header: { Text("HiDPI 缩放") } footer: {
            if editor.plan.flexible {
                Text("默认按原生比例生成，宽度从面板的三分之一到全宽。边界留空或填 0 使用默认值。")
            }
        }
    }

    private var custom: some View {
        Section("自定尺寸") {
            ForEach(draft.custom) { row in
                let id = row.wrappedValue.id
                HStack {
                    dimensions("桌面尺寸", row: row, width: "宽", height: "高")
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

private struct ScalingPreview: View {
    @Environment(\.dismiss) private var dismiss
    let sizes: [DisplayOverride.Size]
    let availability: ScalingAvailability

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("缩放预览").font(.title2.bold())
            Text("已合并重复尺寸。最右列显示当前系统实际提供的模式。").foregroundStyle(.secondary)
            HStack {
                Text("桌面尺寸").frame(width: 148, alignment: .leading)
                Text("HiDPI 渲染尺寸").frame(width: 165, alignment: .leading)
                Text("当前可用")
            }.font(.headline).padding(.horizontal, 14)
            List(sizes, id: \.self) { size in
                HStack {
                    Text(size.label).frame(width: 148, alignment: .leading)
                    Text("\(size.width * 2, format: .number.grouping(.never)) × \(size.height * 2, format: .number.grouping(.never))")
                        .frame(width: 165, alignment: .leading)
                    Text(availability.status(size)).foregroundStyle(.secondary)
                }.monospacedDigit()
            }.listStyle(.bordered(alternatesRowBackgrounds: true))
            HStack {
                Text("共 \(sizes.count) 个尺寸").foregroundStyle(.secondary)
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 540, height: 450)
    }
}
