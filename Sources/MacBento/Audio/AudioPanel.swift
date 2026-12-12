/**
 * [INPUT]: WindowVisibility 报告各窗口可见性。AudioController 提供当前读数和按设备保存的音效。
 * [OUTPUT]: AudioPanel 切换系统输出，调整主音量，打开指定设备的调音面板。
 * [POS]: 声音页与调音单各自申请设备通知。查看或编辑音效不会启动系统音频流。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
struct AudioPanel: View {
    @ObservedObject private var audio = AudioController.shared
    @State private var tuning: SoftwareAudioRack?

    var body: some View {
        Form {
            Section("声音输出") {
                if audio.outputs.isEmpty {
                    LabeledContent("输出设备", value: "未找到输出设备")
                } else {
                    Picker("输出设备", selection: Binding(get: { audio.outputID }, set: { audio.selectOutput($0) })) {
                        if !audio.outputs.contains(where: { $0.id == audio.outputID }) {
                            Text("未选择").tag(audio.outputID)
                        }
                        ForEach(audio.outputs) { device in
                            Text(device.name).tag(device.id).disabled(!device.selectable)
                        }
                    }
                }
                Text("使用默认输出的应用会跟随切换。已启用的音效保留在原设备上。")
                    .foregroundStyle(.secondary).font(.callout)
            }
            if audio.outputID != 0 {
                Section("音量") {
                    if audio.volume != nil || audio.canSetVolume {
                        let label = audio.route.volume.label
                        LabeledContent(label) {
                            HStack {
                                Slider(value: Binding(get: { audio.volume ?? 0 }, set: { audio.setVolume($0) })) {
                                    Text(label)
                                }.labelsHidden().disabled(!audio.canSetVolume)
                                if let volume = audio.volume {
                                    Text(volume, format: .percent.precision(.fractionLength(0)))
                                        .monospacedDigit().frame(minWidth: 45, alignment: .trailing)
                                } else { Text("手动").foregroundStyle(.secondary) }
                            }
                        }
                    }
                    if let muted = audio.muted {
                        Toggle(audio.route.softwareMute ? "软件静音" : "硬件静音",
                               isOn: Binding(get: { audio.muted ?? muted }, set: { value in
                            if value != audio.muted { audio.toggleMute() }
                        })).disabled(!audio.canMute)
                    }
                    if !audio.canSetVolume {
                        Text("当前无法调节主音量。可在下方检查软件音量设置，或使用设备按键。")
                            .foregroundStyle(.secondary)
                    }
                    if let rack = audio.currentRack, rack.running,
                       rack.profile.routing.combines, rack.profile.routing.showComponents {
                        if audio.nativeWritable {
                            AudioKnob("硬件分量", Binding(get: { audio.nativeVolume ?? 0 },
                                                       set: { audio.setNativeVolume($0) }), 0...1, .percent)
                        }
                        if rack.profile.routing.provideVolume {
                            AudioKnob("软件分量", Binding(get: { rack.profile.level },
                                                       set: { rack.profile.level = $0 }), 0...1, .percent)
                        }
                    }
                    if let warning = audio.warning {
                        Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                }
                if let balance = audio.balance {
                    Section("立体声") {
                        LabeledContent("左右平衡") {
                            Slider(value: Binding(get: { audio.balance ?? balance }, set: { audio.setBalance($0) })) {
                                Text("左右平衡")
                            } minimumValueLabel: { Text("左") } maximumValueLabel: { Text("右") }
                            .labelsHidden().disabled(!audio.canBalance)
                            Button("居中") { audio.setBalance(0.5) }
                                .disabled(!audio.canBalance || abs(balance - 0.5) < 0.001)
                        }
                    }
                }
            }
            Section {
                ForEach(audio.outputs) { device in
                    if let rack = audio.rack(for: device) {
                        AudioRackRow(rack: rack, isDefault: device.id == audio.outputID) { tuning = rack }
                    } else {
                        LabeledContent(device.name, value: "无法唯一识别设备")
                    }
                }
            } header: { Text("软件音效 · 实验功能") } footer: {
                Text("仅启用时请求系统音频录制权限。支持独立的双声道输出。音频留在本机内存，不录制文件。")
            }
        }
        .formStyle(.grouped)
        .modifier(AudioWindowDemand(audio: audio))
        .onChange(of: audio.outputs) {
            if let tuning, !audio.outputs.contains(where: { audio.rack(for: $0) === tuning }) { self.tuning = nil }
        }
        .sheet(item: $tuning) { AudioMixer(rack: $0).modifier(AudioWindowDemand(audio: audio)) }
    }
}

// MARK: - 调音单可遮住父窗口。每个可见窗口独立占用一份监听需求。
@MainActor
private struct AudioWindowDemand: ViewModifier {
    let audio: AudioController
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .background(WindowVisibility { audio.setVisible($0, for: .window(id)) })
            .onDisappear { audio.setVisible(false, for: .window(id)) }
    }
}

private struct AudioRackRow: View {
    @ObservedObject var rack: SoftwareAudioRack
    let isDefault: Bool
    let open: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "waveform").foregroundStyle(rack.running ? Color.accentColor : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(rack.name).lineLimit(1)
                Text((isDefault ? "默认输出  ·  " : "") + rack.status)
                    .foregroundStyle(.secondary).font(.callout)
            }
            Spacer()
            Button("调音…", action: open)
        }
    }
}

extension SoftwareAudioRack {
    var status: String {
        switch state {
        case .running: "音效已启用"
        case .stopped: "音效已关闭"
        case .suspended: "等待系统唤醒"
        case .failed: "音效已中断"
        }
    }
}
