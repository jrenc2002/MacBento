/**
 * [INPUT]: 按需读取 SystemColor，订阅应用激活和显示器变化通知。
 * [OUTPUT]: SystemColorSection 展示系统夜览、色温、定时和原彩显示开关。
 * [POS]: ColorPanel 的全局设置区。合并编辑后再写入，空闲时无需轮询。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
struct SystemColorSection: View {
    @StateObject private var model = Model()

    var body: some View {
        Section {
            if let night = model.state.night {
                Toggle("夜览", isOn: Binding(get: { night.enabled }, set: { model.refresh(.night($0)) }))
                if model.state.warmth != nil {
                    LabeledContent("夜览色温") {
                        Slider(value: $model.warmth, in: 0...1, step: 0.01) {
                            Text("夜览色温")
                        } minimumValueLabel: { Text("较冷") } maximumValueLabel: { Text("较暖") }
                        onEditingChanged: { editing in
                            if !editing { model.refresh(.warmth(model.warmth)) }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 320)
                    }
                }
                if let mode = night.mode, model.state.canSetMode {
                    Picker("定时", selection: Binding(get: { mode }, set: { model.refresh(.mode($0)) })) {
                        Text("关闭").tag(NightShiftStatus.Mode.off)
                        Text("日落到日出").tag(NightShiftStatus.Mode.sunset).disabled(!night.permitsSunset)
                        Text("自定").tag(NightShiftStatus.Mode.custom)
                    }
                    if mode == .custom, let interval = night.interval, model.state.canSetInterval {
                        HStack {
                            DatePicker("开始", selection: model.time(\.start), displayedComponents: .hourAndMinute)
                            DatePicker("结束", selection: model.time(\.end), displayedComponents: .hourAndMinute)
                            Button("保存时段") { model.refresh(.interval(model.interval)) }
                                .disabled(interval == model.interval || model.interval.fields == nil)
                        }
                        .environment(\.timeZone, .gmt)
                    }
                }
            }
            if let tone = model.state.trueTone {
                Toggle("原彩显示", isOn: Binding(get: { tone }, set: { model.refresh(.trueTone($0)) }))
            }
            if let warning = model.state.warning {
                Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            HStack {
                if model.busy {
                    ProgressView().controlSize(.small)
                } else if model.state.trueTone == nil && model.state.night == nil {
                    Text("无法读取夜览和原彩显示。").foregroundStyle(.secondary)
                }
                Spacer()
                if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") {
                    Link("显示器设置…", destination: url)
                }
            }
        } header: {
            Text("系统色彩")
        } footer: {
            Text("这些设置由 macOS 保留，影响所有受支持的屏幕。")
        }
        .disabled(model.busy)
        .onAppear { model.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            model.refresh()
        }
    }

    @MainActor
    private final class Model: ObservableObject {
        private let system = SystemColor()
        @Published var state = SystemColor.Snapshot()
        @Published var warmth: Float = 0
        @Published var interval = NightShiftStatus.Interval(start: 0, end: 0)
        @Published var busy = false

        func refresh(_ change: SystemColor.Change? = nil) {
            guard !busy else { return }
            busy = true
            Task {
                if let change { state = await system.update(change) }
                else { state = await system.read() }
                if let value = state.warmth { warmth = value }
                if let value = state.night?.interval { interval = value }
                busy = false
            }
        }

        // 夜览时段只有当地时分。用固定日期和时区避免夏令时跳变。
        func time(_ key: WritableKeyPath<NightShiftStatus.Interval, Int>) -> Binding<Date> {
            Binding {
                Date(timeIntervalSinceReferenceDate: Double(self.interval[keyPath: key] * 60))
            } set: { date in
                self.interval[keyPath: key] = Int(date.timeIntervalSinceReferenceDate / 60) % 1440
            }
        }
    }
}
