/**
 * [INPUT]: Workspace 分发组调节，ColorController 发布每屏状态，SystemColorSection 独立读取全局状态。
 * [OUTPUT]: ColorPanel(displayID:) 提供调光、白点、曲线、系统色彩和 ICC 制作。
 * [POS]: Color 的详情页。分开呈现临时调节、全局系统设置与单屏持久配置。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import ColorSync
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct ColorPanel: View {
    @EnvironmentObject private var workspace: Workspace
    let displayID: CGDirectDisplayID
    @ObservedObject private var controller = ColorController.shared
    @State private var profiles: [DisplayProfile] = []
    @State private var selected: ProfileSelection?
    @State private var loading = true
    @State private var retouch = RetouchProfile()
    @State private var importing = false
    @State private var generating = false
    @State private var issue: String?

    var body: some View {
        Form {
            if let warning = controller.warnings[displayID] {
                Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            Section {
                let light = Binding(get: { controller.brightness(for: displayID) },
                                    set: { workspace.dim(displayID, to: $0) })
                control("软件调光", symbol: "sun.max", value: light, range: 0...1)
                control("色温", symbol: "thermometer.medium", value: binding(\.temperature), range: -1...1) {
                    let amount = Int((abs($0) * 100).rounded())
                    return amount == 0 ? "原色" : ($0 < 0 ? "冷 " : "暖 ") + "\(amount)"
                }
                control("对比度", symbol: "circle.lefthalf.filled", value: binding(\.contrast), range: 0.6...1.6)
                control("伽马", symbol: "function", value: binding(\.gamma), range: 0.5...2) {
                    String(format: "%.2f", $0)
                }
            } header: {
                Text("画面")
            } footer: {
                Text("软件调光不会改变背光。调至最低时，仍保留一成画面。")
            }
            .disabled(controller.trialID == displayID)
            Section {
                control("红色", symbol: "r.circle", value: binding(\.red), range: 0.5...1.5)
                control("绿色", symbol: "g.circle", value: binding(\.green), range: 0.5...1.5)
                control("蓝色", symbol: "b.circle", value: binding(\.blue), range: 0.5...1.5)
                Button("还原调光和色彩") { controller.reset(displayID) }
            } header: {
                Text("通道增益")
            } footer: {
                Text("退出应用时，调光和色彩会自动还原。")
            }
            .disabled(controller.trialID == displayID)
            SystemColorSection()
                .disabled(controller.trialID != nil)
            profileSection
                .disabled(controller.trialID == displayID || generating)
            retouchSection
        }
        .formStyle(.grouped)
        .task(id: displayID) { await reloadProfiles() }
        .onChange(of: controller.trialID) { _, _ in selected = ProfileSelection.read(displayID) }
        .fileImporter(isPresented: $importing, allowedContentTypes: [UTType(filenameExtension: "cube") ?? .plainText]) {
            result in
            Task {
                do {
                    let url = try result.get()
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    retouch.cube = try await StreamCube.load(url)
                    issue = nil
                } catch { issue = error.localizedDescription }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            selected = ProfileSelection.read(displayID)
        }
    }

    private var retouchSection: some View {
        Section {
            if controller.trialID == displayID {
                HStack {
                    Text("\(controller.seconds) 秒后恢复原配置").monospacedDigit()
                    Spacer()
                    Button("立即恢复") { controller.finishTrial(keep: false) }
                    Button("保留配置") { controller.finishTrial(keep: true) }.buttonStyle(.borderedProminent)
                }
            } else {
                Group {
                    control("饱和度", symbol: "drop", value: $retouch.saturation, range: 0...2)
                    control("色相", symbol: "paintpalette", value: $retouch.hue, range: -180...180, step: 1) {
                        "\(Int($0.rounded()))°"
                    }
                    LabeledContent("三维色表") {
                        if let cube = retouch.cube {
                            Text(verbatim: cube.name).lineLimit(1).truncationMode(.middle)
                            Button("移除") { retouch.cube = nil }
                        }
                        Button("导入 .cube…") { importing = true }
                    }
                    if retouch.cube != nil {
                        control("色表强度", symbol: "cube", value: $retouch.strength, range: 0...1)
                    }
                    HStack {
                        Button("重置参数") {
                            retouch = RetouchProfile()
                            issue = nil
                        }
                        Spacer()
                        if generating { ProgressView().controlSize(.small) }
                        Button("导出 ICC…") { Task { await saveProfile(preview: false) } }
                        Button("保存并试用…") { Task { await saveProfile(preview: true) } }
                            .disabled(selected == nil || controller.trialID != nil)
                    }
                    .disabled(retouch.isNeutral)
                }
                .disabled(generating || loading)
            }
            if let issue {
                Label(issue, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
        } header: {
            Text("制作桌面色彩配置 · 实验性")
        } footer: {
            Text("基于当前配置另存新文件。试用 15 秒，未确认自动恢复。请保留正在使用的文件。仅影响经 ColorSync 转换的画面，部分游戏和 HDR 内容会绕过转换。")
        }
    }

    private func saveProfile(preview: Bool) async {
        guard !generating else { return }
        generating = true
        issue = nil
        defer { generating = false }
        do {
            let original = ProfileSelection.read(displayID)
            if preview && original == nil { throw RetouchProfile.Issue.changed }
            guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue(),
                  let base = ColorSyncProfileCreateWithDisplayID(displayID)?.takeRetainedValue(),
                  let bytes = ColorSyncProfileCopyData(base, nil)?.takeRetainedValue() as Data?
            else { throw RetouchProfile.Issue.unsupported }
            let name = "OpenBetterDisplay-" + UUID().uuidString.prefix(8)
            let style = retouch
            let output = try await Task.detached(priority: .userInitiated) {
                try style.generate(from: bytes, name: String(name))
            }.value
            let panel = NSSavePanel()
            panel.nameFieldStringValue = name + ".icc"
            panel.allowedContentTypes = [UTType(filenameExtension: "icc") ?? .data]
            panel.prompt = preview ? "保存并试用" : "导出"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            try output.write(to: url, options: .withoutOverwriting)
            if preview, let original {
                try controller.tryProfile(.custom(url), replacing: original, for: displayID, uuid: uuid)
            }
        } catch { issue = error.localizedDescription }
    }

    @ViewBuilder
    private var profileSection: some View {
        Section {
            if loading {
                LabeledContent("读取系统配置") { ProgressView().controlSize(.small) }
            } else if let selected {
                Picker("色彩描述文件", selection: Binding(get: { selected }, set: { choose($0) })) {
                    Text("显示器出厂配置").tag(ProfileSelection.factory)
                    if case let .custom(url) = selected, !profiles.contains(where: { $0.id == url }) {
                        Text(url.lastPathComponent).tag(selected)
                    }
                    ForEach(profiles) { profile in
                        Text(profile.name).tag(ProfileSelection.custom(profile.id))
                    }
                }
                if let previous = controller.previousProfile(for: displayID), previous != selected {
                    Button("恢复上一次配置") { choose(previous) }
                }
            } else {
                Text("系统未提供此屏幕的色彩配置。").foregroundStyle(.secondary)
            }
        } header: {
            Text("系统色彩配置 · ICC")
        } footer: {
            Text("切换配置会重置色温、对比度、伽马和通道增益。系统会在退出应用后保留配置。")
        }
    }

    private func choose(_ profile: ProfileSelection) {
        controller.select(profile, for: displayID)
        selected = ProfileSelection.read(displayID)
    }

    private func reloadProfiles() async {
        loading = true
        let installed = await Task.detached(priority: .utility) { DisplayProfile.installed() }.value
        guard !Task.isCancelled else { return }
        profiles = installed
        selected = ProfileSelection.read(displayID)
        loading = false
    }

    private func binding(_ key: WritableKeyPath<ToneSettings, Double>) -> Binding<Double> {
        Binding {
            controller.settings(for: displayID)[keyPath: key]
        } set: { value in
            workspace.adjustTone(displayID, channel: key, value: value)
        }
    }

    private func control(_ title: String, symbol: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double = 0.01,
                         format: (Double) -> String = { "\(Int(($0 * 100).rounded()))%" }) -> some View {
        LabeledContent {
            Slider(value: value, in: range, step: step) { Text(title) }
                .labelsHidden()
                .frame(maxWidth: 320)
                .accessibilityValue(format(value.wrappedValue))
            Text(format(value.wrappedValue))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 54, alignment: .trailing)
        } label: {
            Label(title, systemImage: symbol).frame(minWidth: 96, alignment: .leading)
        }
    }
}
