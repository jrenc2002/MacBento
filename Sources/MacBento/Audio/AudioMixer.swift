/**
 * [INPUT]: SoftwareAudioRack 提供固定输出、会话状态、实时计量和按设备保存的设置。
 * [OUTPUT]: AudioMixer 明确确认启停，分开音量来源、调音和电平表。AudioKnob 同步滑块与数值输入。
 * [POS]: 仅电平表可见且会话运行时才更新读数。关闭面板不停止设备会话。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI
import AudioDSP

struct AudioKnob: View {
    enum Unit: String {
        case percent = "%", gain = "dB", hz = "Hz", ms = "ms", ratio = "∶1", scalar = ""
    }

    private let title: String
    private let value: Binding<Double>
    private let range: ClosedRange<Double>
    private let unit: Unit

    init(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ unit: Unit = .scalar) {
        self.title = title
        self.value = value
        self.range = range
        self.unit = unit
    }

    private var scale: Double { unit == .percent ? 100 : 1 }

    private var entry: Binding<Double> {
        Binding(get: { value.wrappedValue * scale }, set: { number in
            guard number.isFinite else { return }
            value.wrappedValue = min(range.upperBound, max(range.lowerBound, number / scale))
        })
    }

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 7) {
                Slider(value: value, in: range) { Text(title) }.labelsHidden().frame(maxWidth: 250)
                TextField(title, value: entry, format: .number.grouping(.never).precision(.fractionLength(0...1)))
                    .labelsHidden().textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing)
                    .monospacedDigit().frame(width: 65)
                Text(unit.rawValue).foregroundStyle(.secondary).frame(width: 25, alignment: .leading)
            }
        }
    }
}

struct AudioMixer: View {
    enum Page: String, CaseIterable {
        case level = "音量", equalizer = "均衡器", channels = "声道", filters = "滤波", dynamics = "动态", meters = "电平"
    }
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var rack: SoftwareAudioRack
    @State private var page: Page
    @State private var confirm = false
    @State private var stopping = false

    init(rack: SoftwareAudioRack, page: Page = .level) {
        self.rack = rack
        _page = State(initialValue: page)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "slider.vertical.3").font(.title2).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 3) {
                    Text(rack.name).font(.headline).lineLimit(1)
                    Text(rack.status).foregroundStyle(.secondary)
                }
                Spacer()
                if rack.failure != nil {
                    Button("停用") { rack.stop() }
                    Button("重新启动…") { confirmChange() }
                } else {
                    Button(rack.running ? "停用音效…" : "启用音效…") { confirmChange() }
                        .disabled(rack.state == .suspended)
                }
            }.padding(.horizontal, 22).padding(.vertical, 16)
            Picker("调音项目", selection: $page) {
                ForEach(Page.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).labelsHidden().padding(.horizontal, 20)
            if let error = rack.failure {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange).padding(.horizontal, 20).padding(.top, 10)
            }
            Form {
                switch page {
                case .level: AudioRoutes(profile: $rack.profile)
                case .meters: AudioMeterView(rack: rack)
                default: AudioTuningControls(page: page, tuning: $rack.profile.tuning)
                }
            }.formStyle(.grouped).id(page)
            Divider()
            HStack {
                Toggle("暂停调音", isOn: $rack.profile.tuning.bypass)
                    .help("保留软件音量、静音与最终限幅。")
                Button("重置调音") { rack.profile.tuning = AudioTuning() }
                    .help("重置均衡器、声道、滤波和动态参数。保留音量设置。")
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
            }.padding(.horizontal, 20).padding(.vertical, 14)
        }
        .frame(width: 620, height: 610)
        .background(Color(nsColor: .windowBackgroundColor))
        .alert(stopping ? "停用这台设备的音效？" : "启用这台设备的音效？", isPresented: $confirm) {
            Button("取消", role: .cancel) {}
            if stopping {
                Button("停用") { rack.stop() }
            } else {
                Button("启用") { rack.start() }
            }
        } message: {
            Text(stopping ?
                 "停用后软件音量与静音会失效。请先确认设备自身的音量合适。" :
                 "仅为“\(rack.name)”在本机实时调音。系统会请求音频录制权限。不会保存或上传音频。请先调低硬件音量。退出或设备断开时，软件音量和静音会失效。")
        }
    }

    private func confirmChange() {
        stopping = rack.running
        confirm = true
    }
}

private struct AudioRoutes: View {
    @Binding var profile: AudioProfile
    private var route: Binding<AudioRouting> { $profile.routing }
    private var map: Binding<VolumeMapping> { $profile.mapping }

    var body: some View {
        Section {
            Toggle("提供软件音量与静音", isOn: route.provideVolume)
            if profile.routing.provideVolume {
                AudioKnob("软件音量", $profile.level, 0...1, .percent)
                if !profile.routing.combines { AudioKnob("音量曲线", $profile.curve, 1...5) }
            } else {
                Toggle("只提供软件静音", isOn: route.provideMute)
            }
            if profile.routing.canProvideMute {
                Toggle("软件静音", isOn: $profile.muted)
            }
            Toggle("优先使用可用的硬件控制", isOn: route.preferHardware)
                .disabled(profile.routing.explicit || !profile.routing.canProvideMute)
        } header: { Text("软件音量") } footer: {
            Text("音量和静音各自选择来源。关闭这两项仍可调音。设置按设备保存，每次启动应用后需手动启用音效。")
        }

        Section {
            Toggle("自定音量与静音来源", isOn: route.explicit)
            if profile.routing.explicit {
                Picker("主音量", selection: route.volumeMethod) {
                    ForEach(AudioRoute.Volume.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                Picker("静音", selection: route.useSoftwareMute) {
                    Text("软件静音").tag(true)
                    Text("硬件静音").tag(false)
                }
                if !profile.routing.provideVolume && profile.routing.volumeMethod != .hardware {
                    Text("请先启用软件音量。").foregroundStyle(.orange)
                }
                if !profile.routing.canProvideMute && profile.routing.useSoftwareMute {
                    Text("请先启用软件静音。").foregroundStyle(.orange)
                }
                Toggle("调高或调低主音量时取消静音", isOn: route.unmuteOnChange)
            }
        } header: { Text("菜单栏与快捷键") } footer: {
            Text("主音量控制当前默认设备。在其他输出上启用的音效不会跟随切换。")
        }
        if profile.routing.combines {
            Section {
                AudioKnob("最低硬件音量", Binding(get: { profile.mapping.minimum },
                                              set: { profile.mapping.minimum = min($0, profile.mapping.maximum) }), 0...1, .percent)
                AudioKnob("最高硬件音量", Binding(get: { profile.mapping.maximum },
                                              set: { profile.mapping.maximum = max($0, profile.mapping.minimum) }), 0...1, .percent)
                AudioKnob("切换点", map.switchover, 0.01...0.99, .percent)
                AudioKnob("重叠范围", map.overlap, 0...0.98, .percent)
                AudioKnob("软件音量曲线", map.curve, 1...5)
                Toggle("组合音量为零时静音", isOn: route.muteAtZero)
                Toggle("在声音页显示分量滑块", isOn: route.showComponents)
            } header: { Text("组合音量") } footer: {
                Text("低音量时保持硬件下限，用软件继续调低。切换点两侧可同时调节。移动主音量滑块后按新范围同步。")
            }
        }
        if profile.routing.explicit {
            Button("恢复默认组合设置") {
                var defaults = AudioRouting()
                defaults.preferHardware = profile.routing.preferHardware
                defaults.provideVolume = profile.routing.provideVolume
                defaults.provideMute = profile.routing.provideMute
                profile.routing = defaults
                profile.mapping = VolumeMapping()
            }
        }
    }
}

private struct AudioMeterView: View {
    @ObservedObject var rack: SoftwareAudioRack

    var body: some View {
        Toggle("显示电平表", isOn: $rack.profile.showMeters)
        if rack.profile.showMeters {
            if rack.running {
                TimelineView(.periodic(from: .now, by: 0.15)) { _ in
                    if let m = rack.meters(), m.frames > 0 {
                        VStack(alignment: .leading, spacing: 14) {
                            meter("输入峰值", m.inputPeak)
                            meter("输入均方根", m.inputRMS)
                            meter("输出峰值", m.outputPeak)
                            meter("输出均方根", m.outputRMS)
                            Divider()
                            LabeledContent("自动预留", value: String(format: "%.1f dB", m.headroomDB))
                            HStack {
                                Text(m.clipped ? "检测到削波" : "未检测到削波")
                                    .foregroundStyle(m.clipped ? Color.red : Color.primary)
                                Spacer()
                                Button("清除削波记录", systemImage: "arrow.clockwise") { rack.clearClip() }
                                    .labelStyle(.iconOnly).disabled(!m.clipped)
                            }
                        }.padding(.vertical, 8)
                    } else { Text("等待首个音频块。") }
                }
            } else {
                Text("启用音效后，播放声音以查看输入和输出电平。")
            }
            Text("读数表示数字信号强度，无法测量扬声器的实际响度。").foregroundStyle(.secondary)
        }
    }

    private func meter(_ name: String, _ amplitude: Float) -> some View {
        let db = 20 * log10(Double(max(amplitude, 0.0000001)))
        return HStack {
            Text(name).frame(width: 80, alignment: .leading)
            ProgressView(value: max(0, min(1, (db + 72) / 72))).progressViewStyle(.linear)
            Text(amplitude > 0 ? String(format: "%.1f dBFS", db) : "−∞ dBFS")
                .monospacedDigit().frame(width: 110, alignment: .trailing)
        }
    }
}
