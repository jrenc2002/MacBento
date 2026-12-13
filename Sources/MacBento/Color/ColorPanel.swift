/**
 * [INPUT]: Workspace 提供屏幕身份和分组调节。ColorPresetSection 只写当页屏幕。ProfileTrialControls 与独立确认窗共用试用动作。ProfileFavorites 按设备保存已安装配置。
 * [OUTPUT]: ColorPanel(displayID:) 提供命名色彩预设、分通道明暗曲线、调色暂停、系统色彩、ICC 收藏、试用与制作。
 * [POS]: Color 的详情页。当前通道只影响滑块的编辑目标，所有通道参数保存在单屏会话中。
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
    @State private var toneChannel = ToneChannel.all
    @State private var profiles: [DisplayProfile] = []
    @State private var selected: ProfileSelection?
    @State private var favoriteRows = [ProfileFavorites.Row]()
    @State private var activeProfile: DisplayProfile?
    @State private var favoriteMessage: String?
    @State private var profileRevision = UUID()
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
                Toggle("暂停此屏幕的调色", isOn: Binding(
                    get: { controller.isSuspended(for: displayID) },
                    set: { controller.setSuspended($0, for: displayID) }
                ))
                control("色温", symbol: "thermometer.medium", value: binding(\.temperature), range: ToneSettings.offsetRange) {
                    let amount = Int((abs($0) * 100).rounded())
                    return amount == 0 ? "原色" : ($0 < 0 ? "冷 " : "暖 ") + "\(amount)"
                }
                control("对比度", symbol: "circle.lefthalf.filled", value: binding(\.contrast), range: ToneSettings.contrastRange)
            } header: {
                Text("画面")
            } footer: {
                Text(controller.isSuspended(for: displayID)
                     ? "暂停仅影响色温、对比度、明暗曲线和通道增益。继续后应用最新参数。"
                     : "软件调光不会改变背光。调至最低时，仍保留一成画面。")
            }
            .disabled(controller.trialID == displayID)
            if let display = workspace.screens.first(where: { $0.id == displayID }) {
                ColorPresetSection(displayID: displayID, displayUUID: display.uuid)
                    .id(display.uuid)
                    .disabled(controller.trialID == displayID)
            }
            curveSection
                .disabled(controller.trialID == displayID)
            Section {
                control("红色", symbol: "r.circle", value: binding(\.red), range: ToneSettings.gainRange)
                control("绿色", symbol: "g.circle", value: binding(\.green), range: ToneSettings.gainRange)
                control("蓝色", symbol: "b.circle", value: binding(\.blue), range: ToneSettings.gainRange)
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
            if controller.trialID == displayID {
                trialSection
            } else {
                retouchSection
            }
        }
        .formStyle(.grouped)
        .task(id: profileRevision) { await reloadProfiles() }
        .onChange(of: displayID) { _, _ in profileRevision = UUID() }
        .onChange(of: controller.trialID) { _, _ in refreshSelection() }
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
            profileRevision = UUID()
        }
        .onReceive(DistributedNotificationCenter.default().publisher(for:
            Notification.Name(kColorSyncDisplayDeviceProfilesNotification.takeUnretainedValue() as String)
        ).receive(on: RunLoop.main)) { _ in
            refreshSelection()
        }
    }

    // MARK: - 切换通道只换参数路径，继续复用同组屏幕的单项同步。

    private enum ToneChannel: String, CaseIterable {
        case all = "全部", red = "红", green = "绿", blue = "蓝"

        typealias Parameter = WritableKeyPath<ToneSettings, Double>

        var keys: (gamma: Parameter, highlights: Parameter, shadows: Parameter) {
            switch self {
            case .all: return (\.gamma, \.highlights, \.shadows)
            case .red: return (\.redCurve.gamma, \.redCurve.highlights, \.redCurve.shadows)
            case .green: return (\.greenCurve.gamma, \.greenCurve.highlights, \.greenCurve.shadows)
            case .blue: return (\.blueCurve.gamma, \.blueCurve.highlights, \.blueCurve.shadows)
            }
        }
    }

    private var curveSection: some View {
        let keys = toneChannel.keys
        let percent: (Double) -> String = {
            let value = Int(($0 * 100).rounded())
            return value > 0 ? "+\(value)%" : "\(value)%"
        }
        return Section {
            Picker("通道", selection: $toneChannel) {
                ForEach(ToneChannel.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            control("伽马", symbol: "function", value: binding(keys.gamma), range: ToneSettings.gammaRange) {
                String(format: "%.2f", $0)
            }
            control("高光", symbol: "sun.max", value: binding(keys.highlights), range: ToneSettings.offsetRange, format: percent)
            control("阴影", symbol: "moon", value: binding(keys.shadows), range: ToneSettings.offsetRange, format: percent)
        } header: {
            Text("明暗曲线")
        } footer: {
            Text("各通道在“全部”的基础上叠加。伽马相乘，高光和阴影分别相加，最大幅度为 100%。")
        }
    }

    // MARK: - 色彩配置

    private var trialSection: some View {
        Section("色彩配置试用") {
            ProfileTrialControls(controller: controller)
        }
    }

    private var retouchSection: some View {
        Section {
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
            let name = "MacBento-" + UUID().uuidString.prefix(8)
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
                if let previous = controller.previousProfile(for: displayID), !previous.matches(selected) {
                    Button("恢复上一次配置") { choose(previous) }
                }
                if !favoriteRows.isEmpty { favoriteControls }
            } else {
                Text("系统未提供此屏幕的色彩配置。").foregroundStyle(.secondary)
            }
        } header: {
            Text("系统色彩配置 · ICC")
        } footer: {
            Text("切换配置会重置色温、对比度、明暗曲线和通道增益。系统会在退出应用后保留配置。")
        }
    }

    private func choose(_ profile: ProfileSelection) {
        controller.select(profile, for: displayID)
        refreshSelection()
    }

    private func reloadProfiles() async {
        loading = true
        let installed = await Task.detached(priority: .utility) { DisplayProfile.installed() }.value
        guard !Task.isCancelled else { return }
        profiles = installed
        refreshSelection()
        loading = false
    }

    private func refreshSelection() {
        let selection = ProfileSelection.read(displayID)
        let file = DisplayProfile.currentURL(displayID)
        activeProfile = file.flatMap { ProfileFavorites.resolve($0, installed: profiles) }
        if case .custom = selection, let activeProfile {
            selected = .custom(activeProfile.id)
        } else {
            selected = selection
        }
        favoriteRows = DisplayCatalog.identity(displayID).map {
            ProfileFavorites(displayUUID: $0).rows(installed: profiles, current: file)
        } ?? []
    }

    private var favoriteControls: some View {
        DisclosureGroup("此屏幕的收藏") {
            ForEach(favoriteRows) { row in
                HStack {
                    Image(systemName: "\(row.id).circle").foregroundStyle(.secondary)
                    if let profile = row.profile {
                        Text(verbatim: profile.name).lineLimit(1).help(profile.id.path)
                    } else if let file = row.saved {
                        Text("已失效 · \(file.lastPathComponent)").lineLimit(1).foregroundStyle(.secondary)
                    } else {
                        Text("未收藏").foregroundStyle(.secondary)
                    }
                    Spacer()
                    if row.isCurrent {
                        Text("使用中").foregroundStyle(.secondary)
                    } else if row.profile != nil {
                        Button("试用") { act(.preview, row) }.disabled(controller.trialID != nil)
                    }
                    if row.saved == nil {
                        Button("收藏当前配置") { act(.save, row) }.disabled(activeProfile == nil)
                    } else {
                        Menu("编辑") {
                            Button("替换为当前配置") { act(.save, row) }.disabled(activeProfile == nil || row.isCurrent)
                            Button("清除收藏") { act(.clear, row) }
                        }
                        .fixedSize()
                    }
                }
            }
            if let favoriteMessage {
                Text(favoriteMessage).foregroundStyle(.orange)
            } else if activeProfile == nil {
                Text("只能收藏已安装的色彩描述文件。").foregroundStyle(.secondary)
            }
        }
    }

    private enum FavoriteAction { case save, clear, preview }

    private func act(_ action: FavoriteAction, _ row: ProfileFavorites.Row) {
        guard let device = DisplayCatalog.identity(displayID), let original = selected else { return }
        let store = ProfileFavorites(displayUUID: device)
        favoriteMessage = nil
        do {
            guard store.urls()[row.id] == row.saved, ProfileSelection.read(displayID)?.matches(original) == true
            else { throw RetouchProfile.Issue.changed }
            switch action {
            case .save:
                guard let url = DisplayProfile.currentURL(displayID) else { throw ProfileFavorites.Issue.unavailable }
                try store.save(url, in: row.id, installed: profiles)
            case .clear:
                try store.clear(row.id)
            case .preview:
                guard let profile = store.available(in: row.id, installed: profiles),
                      let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue()
                else { throw ProfileFavorites.Issue.unavailable }
                try controller.tryProfile(.custom(profile.id), replacing: original, for: displayID, uuid: uuid)
            }
        } catch { favoriteMessage = error.localizedDescription }
        refreshSelection()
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
