/**
 * [INPUT]: CaptureController 提供任务和目的地。CaptureDisplay 枚举桌面。PinnedCaptures 提供最近截图与浮窗数量。
 * [OUTPUT]: CapturePanel 将最近截图交给标注和置顶。CaptureDisplayPicker 共选整屏目标。RecordingQualityOptions 与 RecordingAudioOptions 分开选择本次画质与音源。
 * [POS]: 打开页面或勾选选项均不请求权限。菜单、快捷键和系统工具栏独立于本页的单次画质与音源选择。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
struct CapturePanel: View {
    @ObservedObject private var capture = CaptureController.shared
    @ObservedObject private var pins = PinnedCaptures.shared
    @State private var quality = RecordingQuality()
    @State private var microphone = false
    @State private var systemAudio = false
    @State private var displays = [CaptureDisplay]()
    @State private var selected: CaptureDisplay?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let action = capture.action {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text(capture.message ?? action.title(on: capture.target))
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
                CaptureDisplayPicker(displays: displays, selection: $selected)
                    .disabled(capture.action != nil)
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
                    AnnotationControls(recent: pins.recent, capture: capture)
                    pinControls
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
                    if CapturePlan.supportsStreamRecording {
                        RecordingQualityOptions(quality: $quality)
                            .disabled(capture.action != nil)
                    }
                    RecordingAudioOptions(showClicks: $capture.options.showClicks,
                                          microphone: $microphone, systemAudio: $systemAudio)
                        .disabled(capture.action != nil)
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
        .onAppear {
            displays = CaptureDisplay.current()
            if selected == nil { selected = displays.first(where: \.primary) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            displays = CaptureDisplay.current()
        }
        .onChange(of: capture.action) {
            if capture.action != nil { clearRecordingOptions() }
        }
        .onDisappear {
            clearRecordingOptions()
            capture.cancelPendingAuthorization()
        }
    }

    private func clearRecordingOptions() {
        quality = .init()
        microphone = false
        systemAudio = false
    }

    private func start(_ action: CaptureAction) {
        let origin = CapturePlan.Origin.panel(microphone: microphone, systemAudio: systemAudio, quality: quality)
        clearRecordingOptions()
        capture.run(action, from: origin, display: selected)
    }

    private var pinControls: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Label("图片置顶", systemImage: "pin")
                if pins.loading { ProgressView().controlSize(.small) }
                Spacer()
                Button("置顶最近截图") { pins.pinRecent() }
                    .disabled(!pins.hasRecent || !pins.canPin || capture.action != nil)
                Button("选择图片…") { pins.chooseImage() }
                    .disabled(!pins.canPin || capture.action != nil)
                if pins.hasPins { Button("全部关闭") { pins.closeAll() } }
            }
            if pins.count >= PinnedCaptures.capacity {
                hint("已置顶 \(pins.count) 张。请先关闭一张，再添加图片。")
            } else {
                hint("可置顶本次启动后保存的最近截图或本地图片。最多 \(PinnedCaptures.capacity) 张。可见的图片会出现在截屏和录屏中。")
            }
        }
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
                Toggle("整屏截屏显示指针", isOn: $capture.options.includePointer)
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
                Text(action.title(on: selected)).font(.body.weight(.medium))
            }
            .frame(maxWidth: .infinity, minHeight: 85)
            .toolSurface(radius: 17)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(capture.action != nil || (action.wholeScreen && selected?.available(in: displays) != true))
    }
}

struct RecordingQualityOptions: View {
    @Binding var quality: RecordingQuality

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 20) { pickers }.fixedSize()
                VStack(alignment: .leading, spacing: 8) { pickers }
            }
            .pickerStyle(.menu)
            Text(hint).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var hint: String {
        if quality == .init() { return "仅本次生效。选择较低的帧率或画面尺寸，可减少录制开销。" }
        let size = quality.resolution
        let rate = "仅本次生效。最高每秒 \(quality.frameRate.limit) 帧。"
        guard size != .automatic else { return rate + "保留默认画面上限。" }
        return rate + "等比适应 \(size.longEdge) × \(size.rawValue)，竖屏交换宽高，小画面不放大。"
    }

    @ViewBuilder private var pickers: some View {
        Picker("帧率上限", selection: $quality.frameRate) {
            ForEach(RecordingQuality.FrameRate.allCases, id: \.self) { rate in
                Text(verbatim: rate == .automatic ? "默认" : "\(rate.rawValue) 帧/秒").tag(rate)
            }
        }
        Picker("画面上限", selection: $quality.resolution) {
            ForEach(RecordingQuality.Resolution.allCases, id: \.self) { size in
                Text(verbatim: size == .automatic ? "默认" : "\(size.rawValue)p").tag(size)
            }
        }
    }
}

struct RecordingAudioOptions: View {
    @Binding var showClicks: Bool
    @Binding var microphone: Bool
    @Binding var systemAudio: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 20) { toggles }.fixedSize()
                VStack(alignment: .leading, spacing: 8) { toggles }
            }
            Text("默认无声。麦克风使用默认输入。菜单和快捷键录制保持无声。")
                .foregroundStyle(.secondary)
            if systemAudio {
                Label("选区只限制画面。系统声音含其他应用的播放声和通知声。", systemImage: "speaker.wave.2")
                    .foregroundStyle(.secondary)
            } else if !CapturePlan.supportsStreamRecording {
                Text(SystemRecordingPlan.Issue.unsupported.rawValue).foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var toggles: some View {
        Toggle("显示鼠标点击", isOn: $showClicks)
        if CapturePlan.supportsStreamRecording {
            Toggle("仅本次录入系统声音", isOn: $systemAudio)
        }
        Toggle("仅本次录入麦克风", isOn: $microphone)
    }
}

struct CaptureDisplayPicker: View {
    let displays: [CaptureDisplay]
    @Binding var selection: CaptureDisplay?

    var body: some View {
        let valid = selection?.available(in: displays) == true
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("整屏目标", systemImage: "display.2")
                Spacer()
                Picker("整屏目标", selection: $selection) {
                    if selection == nil || !displays.contains(where: { $0 == selection }) {
                        Text("请重新选择显示器").tag(selection).disabled(true)
                    }
                    ForEach(displays) { display in
                        Text(label(display)).tag(Optional(display))
                            .disabled(!display.available(in: displays))
                    }
                }
                .labelsHidden().pickerStyle(.menu).frame(maxWidth: 330)
            }
            if !valid {
                Text("目标已变化或不可用。请选择可用的显示器。")
                    .foregroundStyle(.orange).font(.callout)
            } else if displays.count > 1 || selection?.mirrored == true {
                Text("仅用于此页的整屏截屏和录屏。镜像组共用一个画面。菜单和快捷键使用主屏。")
                    .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func label(_ display: CaptureDisplay) -> String {
        let frame = display.frame
        let size = "\(Int(frame.width)) × \(Int(frame.height))"
        let repeated = displays.contains { $0.id != display.id && $0.title == display.title }
        let position = repeated ? " (\(Int(frame.minX)), \(Int(frame.minY)))" : ""
        return display.title + " · " + size + position
    }
}
