/**
 * [INPUT]: AudioMixer 传入选中的页面与设备专属 AudioTuning 绑定。
 * [OUTPUT]: AudioTuningControls 分组展示两套均衡器、声道、频率滤波和动态参数。
 * [POS]: 所有滑块和值输入复用 AudioKnob。隐藏的参数保留原值，开关由 AudioDSP 执行。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct AudioTuningControls: View {
    let page: AudioMixer.Page
    @Binding var tuning: AudioTuning
    private static let bands = ["31.25 Hz", "62.5 Hz", "125 Hz", "250 Hz", "500 Hz",
                                "1 kHz", "2 kHz", "4 kHz", "8 kHz", "16 kHz"]

    var body: some View {
        switch page {
        case .equalizer: equalizer
        case .channels: channels
        case .filters: filters
        case .dynamics: dynamics
        default: EmptyView()
        }
    }

    @ViewBuilder private var equalizer: some View {
        Section {
            Picker("均衡器", selection: $tuning.tenBand) {
                Text("低音与高音").tag(false)
                Text("十段均衡").tag(true)
            }.pickerStyle(.segmented)
            if tuning.tenBand {
                ForEach(Self.bands.indices, id: \.self) { i in
                    AudioKnob(Self.bands[i], $tuning.eqDB[i], -12...12, .gain)
                }
            } else {
                AudioKnob("低音", $tuning.bassDB, -12...12, .gain)
                AudioKnob("高音", $tuning.trebleDB, -12...12, .gain)
            }
            Button("归零两套均衡器") { tuning.resetEQ() }
        } header: { Text("频段增益") } footer: {
            Text("两套设置独立保留，只有选中的一套生效。超出采样率支持范围的频段会跳过。")
        }
        Section {
            AudioKnob("低音增强", $tuning.bassBoostDB, 0...12, .gain)
            Toggle("低音量响度补偿", isOn: $tuning.loudness)
        } header: { Text("听感") } footer: {
            Text("低音增强独立于均衡器。已知主音量时，响度补偿会在低音量下提升低频和高频。")
        }
    }

    @ViewBuilder private var channels: some View {
        Section("增益与平衡") {
            AudioKnob("前置增益", $tuning.preampDB, -24...24, .gain)
            AudioKnob("平衡（左 − / 右 +）", $tuning.balance, -1...1, .percent)
            AudioKnob("左声道增益", $tuning.leftDB, -24...24, .gain)
            AudioKnob("右声道增益", $tuning.rightDB, -24...24, .gain)
            AudioKnob("立体声宽度", $tuning.width, 0...2, .percent).disabled(tuning.mono)
        }
        Section {
            Toggle("混合为单声道", isOn: $tuning.mono)
            Toggle("交换左右声道", isOn: $tuning.swap)
            Toggle("左声道反相", isOn: $tuning.invertLeft)
            Toggle("右声道反相", isOn: $tuning.invertRight)
        } footer: {
            Text("交换声道后，增益、平衡和反相仍以实际输出的左右声道为准。")
        }
    }

    @ViewBuilder private var filters: some View {
        Section {
            AudioKnob("高通频率", $tuning.highPassHz, 0...20_000, .hz)
            AudioKnob("低通频率", $tuning.lowPassHz, 20...20_000, .hz)
            AudioKnob("陷波频率", $tuning.notchHz, 0...20_000, .hz)
            if tuning.notchHz > 0 {
                AudioKnob("陷波宽度系数 Q", $tuning.notchQ, 0.1...30)
            }
        } header: { Text("频率滤波") } footer: {
            Text("高通和陷波在 0 Hz 时关闭，低通在 20000 Hz 时关闭。陷波用于衰减指定频率附近的声音。Q 越大，影响范围越窄。")
        }
        Section {
            Toggle("软削波", isOn: $tuning.softClip)
        } header: { Text("输出保护") } footer: {
            Text("软削波逐渐压低较高的峰值。最终输出始终限制单个样本的幅度，无法保证重建波形的峰值。")
        }
    }

    @ViewBuilder private var dynamics: some View {
        Section {
            Toggle("启用压缩器", isOn: $tuning.compressor)
            if tuning.compressor {
                AudioKnob("阈值", $tuning.compressorThresholdDB, -60...0, .gain)
                AudioKnob("压缩比", $tuning.ratio, 1...20, .ratio)
                AudioKnob("启动时间", $tuning.attackMS, 0.1...200, .ms)
                AudioKnob("释放时间", $tuning.releaseMS, 1...2000, .ms)
                AudioKnob("拐点宽度", $tuning.kneeDB, 0...24, .gain)
                AudioKnob("补偿增益", $tuning.makeupDB, 0...24, .gain)
            }
        } header: { Text("压缩器") } footer: {
            Text("超过阈值时降低增益。补偿增益会提高输出，过高会导致削波。")
        }
        Section {
            Toggle("启用噪声门", isOn: $tuning.gate)
            if tuning.gate {
                AudioKnob("阈值", $tuning.gateThresholdDB, -100...0, .gain)
                AudioKnob("启动时间", $tuning.gateAttackMS, 0.1...200, .ms)
                AudioKnob("保持时间", $tuning.gateHoldMS, 0...2000, .ms)
                AudioKnob("释放时间", $tuning.gateReleaseMS, 1...3000, .ms)
                AudioKnob("迟滞", $tuning.hysteresisDB, 0...24, .gain)
                AudioKnob("最大衰减", $tuning.rangeDB, 0...100, .gain)
            }
        } header: { Text("噪声门") } footer: {
            Text("降低停顿间的底噪。压缩器和噪声门在调节软件音量前检测两个声道，左右同步变化。")
        }
    }
}
