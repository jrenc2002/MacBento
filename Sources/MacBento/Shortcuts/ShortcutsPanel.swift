/**
 * [INPUT]: ShortcutController 提供组合和错误。BrightnessTarget 和 VolumeTarget 独立提供选屏规则。MediaKeys 提供顶排按键状态。从应用资源核实系统动作清单。
 * [OUTPUT]: ShortcutsPanel 提供苹果快捷指令入口、外屏硬件与虚拟屏说明、菜单布局、全局按键、连续选档说明、调节步长与启动选项。
 * [POS]: Shortcuts 的设置页。仅在用户切换时写入系统登录项，返回应用时重新读取。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI
import ServiceManagement

@MainActor
struct ShortcutsPanel: View {
    @ObservedObject private var shortcuts = ShortcutController.shared
    @State private var loginStatus = SMAppService.mainApp.status
    @AppStorage("MenuBarOnly") private var menuOnly = false
    @AppStorage(BrightnessTarget.key) private var target = BrightnessTarget.pointer
    @AppStorage(VolumeTarget.key) private var volumeTarget = VolumeTarget.output
    @State private var trusted = false
    @State private var loginError: String?
    @State private var search = ""

    var body: some View {
        Form {
            Section("通用") {
                loginControl
                Toggle("启动时只显示菜单栏图标", isOn: $menuOnly)
                Text("下次启动时生效。右键点击菜单栏图标可打开控制窗口。")
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    Toggle("调整时显示屏幕提示", isOn: $shortcuts.feedbackEnabled)
                    Button("预览") {
                        shortcuts.showFeedback(symbol: "sun.max.fill", title: "亮度预览", value: 0.75)
                    }
                    .disabled(!shortcuts.feedbackEnabled)
                }
            }
            MenuLayoutSection()
            if shortcuts.feedbackEnabled { FeedbackOptions() }
            Section("苹果快捷指令") {
                if Bundle.main.url(forResource: "Metadata", withExtension: "appintents") != nil {
                    LabeledContent {
                        Button("打开快捷指令") {
                            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.shortcuts") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    } label: {
                        Text("在动作搜索中输入 MacBento")
                        Text("读取屏盖、电量、亮度和显示模式。调整背光、软件亮度、分辨率、调色、夜览和原彩显示。")
                    }
                    Text("搜索“外接显示器”可读写音量、静音和对比度。需要已唤醒的独立外屏支持 DDC/CI。")
                        .font(.callout).foregroundStyle(.secondary)
                    Text("先保存虚拟显示器，再搜索“设置虚拟屏连接”。断开时需保留一块已唤醒的独立实体屏。")
                        .font(.callout).foregroundStyle(.secondary)
                    Text("先在“色彩”页保存预设，再用“应用屏幕色彩预设”或“撤销屏幕色彩预设”。")
                        .font(.callout).foregroundStyle(.secondary)
                    Text("显示模式、HDR 和旋转角度会立即生效。先获取原值并保存为变量，稍后可切回。")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    Text("此构建未包含快捷指令清单。请使用提供完整动作的 macOS 程序包。")
                        .foregroundStyle(.secondary)
                }
            }
            MediaKeySection(keys: .shared)
            AdjustmentStepsSection()
            Section("快捷键调节目标") {
                Picker("亮度", selection: $target) {
                    ForEach(BrightnessTarget.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                VolumeTargetPicker(target: $volumeTarget)
                if target == .focus || volumeTarget == .focus {
                    if !trusted {
                        HStack {
                            Text("读取其他应用的焦点窗口需要辅助功能权限。")
                            Spacer()
                            Button("请求授权…") { WindowAccess.requestAccess() }
                        }
                    }
                    Text("窗口跨屏时选覆盖面积最大的屏幕。无法定位时不调节。")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Text(target == .all ? "每块屏幕按自身亮度调节一次，不重复同步组员。" : "单屏硬件或软件亮度调节沿用已启用的显示器组同步。")
                    .font(.callout).foregroundStyle(.secondary)
                Text("组合亮度键只调节已在概览中启用组合亮度的屏幕，不同步组员。")
                    .font(.callout).foregroundStyle(.secondary)
            }
            .onChange(of: target == .focus || volumeTarget == .focus, initial: true) { _, needsAccess in
                if needsAccess { trusted = WindowAccess.trusted }
            }
            Section {
                Text("内建屏专用快捷键不随目标切换。内建屏已断开时，只打开重连页。")
                    .font(.callout).foregroundStyle(.secondary)
                Text("分辨率、HiDPI 和刷新率只调整指针所在屏幕。未确认时自动还原。")
                    .font(.callout).foregroundStyle(.secondary)
                Text("按住“连续选档”沿缩放滑块移动。松开约 1 秒后试用最后一档。连按可改选，回到原档不切换。")
                    .font(.callout).foregroundStyle(.secondary)
                if let error = shortcuts.setupError { warning(error) }
                TextField("筛选快捷键", text: $search, prompt: Text("搜索动作，如分屏、亮度"))
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: search) { shortcuts.cancelRecording() }
                ForEach(ShortcutAction.allCases.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) }, id: \.self) { action in
                    LabeledContent(action.title) {
                        Button {
                            shortcuts.record(action)
                        } label: {
                            Text(label(action)).frame(minWidth: 96)
                        }
                        .tint(shortcuts.recording == action ? Color.accentColor : nil)
                        .disabled(!shortcuts.canRecord)
                        .accessibilityLabel("设置\(action.title)快捷键")
                        .accessibilityValue(label(action))
                        Button {
                            shortcuts.clear(action)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help("清除\(action.title)快捷键")
                        .accessibilityLabel("清除\(action.title)快捷键")
                        .disabled(shortcuts.bindings[action] == nil && shortcuts.errors[action] == nil)
                    }
                    if shortcuts.recording == action {
                        Text("可单按 F1 至 F20。其他键请配合 ⌃、⌥ 或 ⌘。单按 Esc 取消，⌫ 或 ⌦ 清除，Tab 离开。")
                            .font(.callout).foregroundStyle(.secondary)
                    } else if let error = shortcuts.errors[action] { warning(error) }
                }
            } header: {
                Text("全局快捷键")
            } footer: {
                Text("快捷键仅在应用运行时生效。若顶排按键控制亮度或音量，请按住 fn 再按功能键。")
            }
        }
        .formStyle(.grouped)
        .onDisappear { shortcuts.cancelRecording() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            shortcuts.cancelRecording()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginStatus = SMAppService.mainApp.status
            if target == .focus || volumeTarget == .focus { trusted = WindowAccess.trusted }
            loginError = nil
        }
    }

    private func label(_ action: ShortcutAction) -> String {
        if shortcuts.recording == action { return "按下快捷键…" }
        return shortcuts.bindings[action]?.label ?? "录制快捷键"
    }

    @ViewBuilder private var loginControl: some View {
        if Bundle.main.bundleURL.pathExtension == "app" {
            Toggle("登录时启动", isOn: Binding(
                get: { loginStatus == .enabled || loginStatus == .requiresApproval },
                set: { updateLogin($0) }
            ))
            if loginStatus == .requiresApproval {
                HStack {
                    warning("请在系统设置中允许登录时启动。")
                    Spacer()
                    Button("打开登录项") { SMAppService.openSystemSettingsLoginItems() }
                }
            }
            if let loginError { warning(loginError) }
        } else {
            Text("请打开已签名的应用来设置登录启动。")
                .foregroundStyle(.secondary)
        }
    }

    private func updateLogin(_ enabled: Bool) {
        loginError = nil
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            loginError = "无法更改登录项。\(error.localizedDescription)"
        }
        loginStatus = SMAppService.mainApp.status
    }

    private func warning(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.triangle")
            .font(.callout)
            .foregroundStyle(.orange)
    }
}

struct VolumeTargetPicker: View {
    @Binding var target: VolumeTarget

    var body: some View {
        Picker("音量与静音", selection: $target) {
            ForEach(VolumeTarget.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        if target != .output {
            if target == .matching {
                Text("按 macOS 显示的名称匹配。忽略大小写和首尾空格。")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Text("仅调节支持 DDC/CI 的外屏扬声器。找不到唯一外屏时，不调节其他设备。")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
