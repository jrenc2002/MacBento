/**
 * [INPUT]: CaptureController 提供任务、目的地、延时和已核验的输出。共用工具页的玻璃背景。
 * [OUTPUT]: CapturePanel 为三种直接截屏提供临时隐藏调光遮罩的开关。无声录屏和系统工具栏独立运行。
 * [POS]: 工具页只表达用户意图。打开页面不会启动采集或请求权限。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
struct CapturePanel: View {
    @ObservedObject private var capture = CaptureController.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let action = capture.action {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text(capture.message ?? action.title)
                        Spacer()
                        Button(capture.recording ? "停止录屏" : "取消") { capture.stop() }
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
                    }
                    HStack(spacing: 12) {
                        action(.captureScreen, symbol: "display")
                        action(.captureArea, symbol: "viewfinder")
                        action(.captureWindow, symbol: "macwindow")
                    }
                    .groupToolGlass()
                    hint(capture.clipboard ? "直接拷贝到剪贴板。按 Esc 取消选区或窗口截屏。"
                                          : "PNG 保存到“图片/MacBento”。按 Esc 取消选区或窗口截屏。")
                    Toggle("截屏时暂时隐藏软件调光遮罩", isOn: $capture.hideShades)
                        .disabled(capture.action != nil)
                    if capture.hideShades {
                        hint("已调暗的屏幕会暂时变亮。截屏结束或取消后，按最新亮度恢复。")
                    }
                }
                Divider()
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("录屏").font(.headline)
                        Spacer()
                        Label("无声", systemImage: "mic.slash").foregroundStyle(.secondary)
                    }
                    HStack(spacing: 12) {
                        action(.recordScreen, symbol: "video")
                        action(.recordArea, symbol: "rectangle.dashed")
                    }
                    .groupToolGlass()
                    hint("主屏直接录制。选区在拖选结束后录制。点击菜单栏的“停止录屏”，或再按一次相同快捷键。MOV 保存到“影片/MacBento”。")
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
                }
                hint("采集时会暂时隐藏主窗口。倒计时期间，点击菜单栏取消。")
                HStack {
                    Button(CaptureAction.captureToolbar.title, systemImage: "camera.viewfinder") {
                        capture.run(.captureToolbar)
                    }
                    .controlSize(.large)
                    hint("使用系统自己的保存、声音和计时选项。")
                }
            }
            .padding(24)
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func action(_ action: CaptureAction, symbol: String) -> some View {
        Button { capture.run(action) } label: {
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
