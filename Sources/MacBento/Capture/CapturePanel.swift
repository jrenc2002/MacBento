/**
 * [INPUT]: CaptureController 提供任务、目的地与输出。CaptureOptions 保存文件格式、点击效果和录制时限。
 * [OUTPUT]: CapturePanel 只在本次录制请求内传递麦克风选择。离开页面时清空选择并取消待确认的授权。
 * [POS]: 打开页面或勾选选项均不请求权限。菜单、快捷键和系统工具栏独立于本页的单次录音选择。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
struct CapturePanel: View {
    @ObservedObject private var capture = CaptureController.shared
    @State private var microphone = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let action = capture.action {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text(capture.message ?? action.title)
                        Spacer()
                        if !capture.verifying {
                            Button(capture.recording ? "停止录屏" : "取消") { capture.stop() }
                        }
                    }
                } else if let message = capture.message {
                    HStack {
                        Text(message).foregroundStyle(.secondary)
                        if let file = capture.saved {
                            Spacer()
                            Button("在访达中显示", systemImage: "folder") {
                                NSWorkspace.shared.activateFileViewerSelecting([file])
                            }
                            .help(file.lastPathComponent)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("截屏").font(.headline)
                        Spacer()
                        Picker("保存到", selection: $capture.clipboard) {
                            Text("图片").tag(false)
                            Text("剪贴板").tag(true)
                        }
                        .pickerStyle(.segmented).frame(maxWidth: 218)
                        .disabled(capture.action != nil)
                    }
                    HStack(spacing: 12) {
                        action(.captureScreen, symbol: "display")
                        action(.captureArea, symbol: "viewfinder")
                        action(.captureWindow, symbol: "macwindow")
                    }
                    .groupToolGlass()
                    photoSettings.disabled(capture.action != nil)
                }
                Divider()
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("录屏").font(.headline)
                        Spacer()
                        Picker("自动停止", selection: $capture.options.duration) {
                            ForEach(CaptureOptions.durations, id: \.self) { seconds in
                                Text(durationLabel(seconds)).tag(seconds)
                            }
                        }
                        .pickerStyle(.menu).frame(maxWidth: 205)
                        .disabled(capture.action != nil)
                    }
                    HStack(spacing: 12) {
                        action(.recordScreen, symbol: "video")
                        action(.recordArea, symbol: "rectangle.dashed")
                    }
                    .groupToolGlass()
                    HStack(spacing: 22) {
                        Toggle("显示鼠标点击", isOn: $capture.options.showClicks)
                        Toggle("仅本次录入麦克风", isOn: $microphone)
                    }
                    .disabled(capture.action != nil)
                    hint("默认无声。勾选麦克风后，从本页开始录制才会使用默认音频输入。菜单和快捷键录制保持无声。")
                    hint("时长从开始录制算起。可随时点击菜单栏的“停止录屏”，或再按一次相同快捷键。MOV 保存到“影片/MacBento”。")
                }
                Divider()
                HStack {
                    Label("倒计时", systemImage: "timer")
                    Spacer()
                    Picker("倒计时", selection: $capture.delay) {
                        ForEach(CapturePlan.delays, id: \.self) { value in
                            Text(value == 0 ? "关闭" : "\(value) 秒").tag(value)
                        }
                    }
                    .labelsHidden().pickerStyle(.segmented).frame(maxWidth: 265)
                    .disabled(capture.action != nil)
                }
                hint("采集时会暂时隐藏主窗口。倒计时期间，点击菜单栏取消。")
                HStack {
                    Button(CaptureAction.captureToolbar.title, systemImage: "camera.viewfinder") {
                        start(.captureToolbar)
                    }
                    .controlSize(.large)
                    .disabled(capture.action != nil)
                    hint("使用系统自己的保存、声音和计时选项。")
                }
            }
            .padding(24)
        }
        .onChange(of: capture.action) {
            if capture.action != nil { microphone = false }
        }
        .onDisappear {
            microphone = false
            capture.cancelPendingAuthorization()
        }
    }

    private func start(_ action: CaptureAction) {
        let origin = CapturePlan.Origin.panel(microphone: microphone)
        microphone = false
        capture.run(action, from: origin)
    }

    private var photoSettings: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !capture.clipboard {
                HStack {
                    Text("文件格式")
                    Spacer()
                    Picker("文件格式", selection: $capture.options.format) {
                        ForEach(CaptureOptions.Format.allCases, id: \.self) { format in
                            Text(format.title).tag(format)
                        }
                    }
                    .labelsHidden().pickerStyle(.segmented).frame(maxWidth: 237)
                }
            }
            hint(capture.clipboard ? "直接拷贝到剪贴板。按 Esc 取消选区或窗口截屏。"
                                  : "保存到“图片/MacBento”。按 Esc 取消选区或窗口截屏。")
            HStack(spacing: 22) {
                Toggle("主屏截屏显示指针", isOn: $capture.options.includePointer)
                Toggle("窗口截屏保留阴影", isOn: $capture.options.includeShadow)
            }
            Toggle("截屏时暂时隐藏软件调光遮罩", isOn: $capture.hideShades)
            if capture.hideShades {
                hint("已调暗的屏幕会暂时变亮。截屏结束或取消后，按最新亮度恢复。")
            }
        }
    }

    private func durationLabel(_ seconds: Int) -> String {
        if seconds == 0 { return "关闭" }
        return seconds < 60 ? "\(seconds) 秒后" : "\(seconds / 60) 分钟后"
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func action(_ action: CaptureAction, symbol: String) -> some View {
        Button { start(action) } label: {
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(action.recording ? Color.red : Color.accentColor)
                    .frame(height: 27)
                Text(action.title).font(.body.weight(.medium))
            }
            .frame(maxWidth: .infinity, minHeight: 85)
            .toolSurface(radius: 17)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(capture.action != nil)
    }
}
