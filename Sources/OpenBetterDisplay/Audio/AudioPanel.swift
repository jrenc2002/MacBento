/**
 * [INPUT]: 观察 AudioController.shared 的默认输出、读数与写入能力
 * [OUTPUT]: 提供 AudioPanel 声音详情页与 AudioQuickControls 菜单行
 * [POS]: 在两个入口复用音量控件，区分系统音频与外接显示器的独立硬件音量
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
struct AudioPanel: View {
    @ObservedObject private var audio = AudioController.shared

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
                Text("切换后，使用系统默认输出的应用会跟随切换。")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            }
            if audio.outputID != 0 {
                Section("音量") {
                    if let volume = audio.volume {
                        LabeledContent("输出音量") { OutputSlider(level: volume) }
                    }
                    if let muted = audio.muted {
                        Toggle("静音", isOn: Binding(get: { audio.muted ?? muted }, set: { value in
                            if value != audio.muted { audio.toggleMute() }
                        })).disabled(!audio.canMute)
                    }
                    if !audio.canSetVolume {
                        Text("此设备未开放系统音量调节。请使用设备按键，或前往外接屏的硬件控制。")
                            .foregroundStyle(.secondary)
                    }
                }
                if let balance = audio.balance {
                    Section("立体声") {
                        LabeledContent("左右平衡") {
                            Slider(value: Binding(get: { audio.balance ?? balance }, set: { audio.setBalance($0) })) {
                                Text("左右平衡")
                            } minimumValueLabel: {
                                Text("左")
                            } maximumValueLabel: {
                                Text("右")
                            }.labelsHidden().disabled(!audio.canBalance)
                            Button("居中") { audio.setBalance(0.5) }
                                .disabled(!audio.canBalance || abs(balance - 0.5) < 0.001)
                        }
                    }
                }
            }
            if let error = audio.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
        }
        .formStyle(.grouped)
        .onAppear { audio.refresh() }
    }
}

@MainActor
struct AudioQuickControls: View {
    @ObservedObject private var audio = AudioController.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(audio.outputName).lineLimit(1).font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                let muted = audio.muted == true
                Button(action: audio.toggleMute) {
                    Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .frame(width: 20)
                }
                .buttonStyle(.plain)
                .disabled(!audio.canMute)
                .help(muted ? "取消静音" : "静音")
                .accessibilityLabel(muted ? "取消静音" : "静音")
                if let volume = audio.volume {
                    OutputSlider(level: volume)
                } else {
                    Text("系统音量不可用").foregroundStyle(.secondary)
                }
            }
            if let error = audio.errorMessage {
                Text(error).font(.caption).foregroundStyle(.orange)
            }
        }.onAppear { audio.refresh() }
    }
}

@MainActor
private struct OutputSlider: View {
    @ObservedObject private var audio = AudioController.shared
    let level: Double

    var body: some View {
        HStack {
            Slider(value: Binding(get: { audio.volume ?? level }, set: { audio.setVolume($0) })) {
                Text("输出音量")
            }.labelsHidden().disabled(!audio.canSetVolume)
            Text(level, format: .percent.precision(.fractionLength(0)))
                .monospacedDigit().frame(minWidth: 45, alignment: .trailing)
        }
    }
}
