/**
 * [INPUT]: BatterySnapshot 和 ProcessInfo 提供系统状态。BatteryDetail 只在打开页面或手动刷新时读取。
 * [OUTPUT]: BatteryPanel 嵌入防休眠设置。分开系统健康状况和带时间的驱动读数。以图文按钮刷新容量与功率。
 * [POS]: Power 原生详情页。仅可见时接入主循环，离开后释放事件源，不保存历史。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI
import IOKit.ps

// MARK: - 系统持有事件源。回调只转发变更信号，不借用视图指针。
private final class PowerEvents {
    static let changed = Notification.Name("MacBento.PowerSourcesDidChange")
    private let source: CFRunLoopSource?

    init() {
        source = IOPSNotificationCreateRunLoopSource({ _ in
            NotificationCenter.default.post(name: PowerEvents.changed, object: nil)
        }, nil)?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
    }

    var listening: Bool { source != nil }

    deinit {
        if let source { CFRunLoopSourceInvalidate(source) }
    }
}

@MainActor
struct BatteryPanel: View {
    @State private var events: PowerEvents?
    @State private var reading = BatterySnapshot(sources: nil)
    @State private var detail: BatteryDetail?
    @State private var lowPowerMode: Bool?
    @State private var thermalState: ProcessInfo.ThermalState?

    var body: some View {
        Form {
            Section {
                HStack(spacing: 22) {
                    BatteryGauge(reading: reading)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 5) {
                        if reading.hasBattery {
                            Text(reading.percent.map { "\($0)%" } ?? "电量未提供")
                                .font(.system(size: reading.percent == nil ? 22 : 42, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                        }
                        Text(reading.status.rawValue).font(.headline)
                        if let estimate = reading.estimate {
                            Text(estimate).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: 0)
                    refreshButton
                }
                .padding(.vertical, 16)
                .padding(.horizontal, 8)
                if events?.listening == false {
                    Label("系统电量通知不可用。可手动刷新。", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            }

            AwakeControls(session: .shared)
            if reading.hasBattery {
                Section("内建电池") {
                    row("系统健康状况", "heart", reading.health)
                    row("循环次数", "arrow.triangle.2.circlepath", detail?.cycles.map { "\($0) 次" })
                }
                if let detail { batteryDetails(detail) }
            }

            Section {
                row("低电量模式", "leaf", lowPowerMode.map { $0 ? "已开启" : "已关闭" })
                row("系统热状态", "thermometer.medium", thermalLabel)
            } header: {
                Text("系统")
            } footer: {
                Text("系统会根据当前负载调整估时。热状态反映整机散热压力。")
            }
        }
        .formStyle(.grouped)
        .onAppear {
            events = PowerEvents()
            refresh()
        }
        .onDisappear {
            events = nil
            detail = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: PowerEvents.changed)) { _ in
            guard events != nil else { return }
            reading = .current
            if !reading.hasBattery { detail = nil }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            if events != nil { lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled }
        }
        .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)) { _ in
            if events != nil { thermalState = ProcessInfo.processInfo.thermalState }
        }
    }

    private func refresh() {
        guard events != nil else { return }
        reading = .current
        detail = BatteryDetail.read(for: reading)
        lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        thermalState = ProcessInfo.processInfo.thermalState
    }

    // MARK: - 状态随系统通知更新。容量与功率保留读取时间，避免将旧估算当成实时负载。
    private func batteryDetails(_ detail: BatteryDetail) -> some View {
        Section {
            row("剩余容量", "battery.50percent", detail.remainingMAh.map { "\($0) mAh" })
            row("满充容量", "battery.100percent", detail.fullMAh.map { "\($0) mAh" })
            row("设计容量", "ruler", detail.designMAh.map { "\($0) mAh" })
            row("满充占设计容量", "percent", detail.designRatio.map {
                $0.formatted(.percent.precision(.fractionLength(1)))
            })
            row("电池电压", "bolt", detail.millivolts.map {
                (Double($0) / 1000).formatted(.number.precision(.fractionLength(3))) + " V"
            })
            row("电池电流", "waveform.path.ecg", detail.milliamps.map { "\($0) mA" })
            row("电池功率估算", "bolt.circle", powerLabel(detail))
            row("适配器标称功率", "powerplug", detail.adapterWatts.map { "\($0) W" })
        } header: {
            HStack {
                Text("容量与功率")
                Spacer()
                Text("读取于 \(detail.sampledAt.formatted(date: .omitted, time: .standard))")
                    .monospacedDigit().foregroundStyle(.secondary)
            }
        } footer: {
            Text("容量比例由驱动读数计算。系统另行评估电池健康状况。点击上方刷新按钮更新读数。")
        }
    }

    private func powerLabel(_ detail: BatteryDetail) -> String? {
        guard let watts = detail.estimatedWatts, let flow = detail.flow else { return nil }
        return flow.rawValue + "  " + watts.formatted(.number.precision(.fractionLength(2))) + " W"
    }

    private var thermalLabel: String? {
        switch thermalState {
        case .nominal: "正常"
        case .fair: "略高"
        case .serious: "较高"
        case .critical: "极高"
        default: nil
        }
    }

    private func row(_ title: String, _ symbol: String, _ value: String?) -> some View {
        LabeledContent {
            Text(value ?? "未提供").monospacedDigit().foregroundStyle(value == nil ? .secondary : .primary)
        } label: {
            Label(title, systemImage: symbol)
        }
    }

    @ViewBuilder private var refreshButton: some View {
        let button = Button(action: refresh) {
            Label("刷新", systemImage: "arrow.clockwise")
                .labelStyle(.titleAndIcon)
                .foregroundStyle(Color(nsColor: .labelColor))
        }
        .help("刷新电池读数")
        .controlSize(.regular)
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            button.buttonStyle(.glass)
        } else {
            button.buttonStyle(.bordered)
        }
        #else
        button.buttonStyle(.bordered)
        #endif
    }
}

// MARK: - 以实际百分数绘制电量，未知值不呈现为零电量。
private struct BatteryGauge: View {
    let reading: BatterySnapshot

    private var tint: Color {
        if reading.status == .charging { return .green }
        if let percentage = reading.percent, percentage <= 20 { return .orange }
        return .green
    }

    var body: some View {
        HStack(spacing: 4) {
            ZStack {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(.secondary.opacity(0.5), lineWidth: 3)
                if let percent = reading.percent {
                    GeometryReader { proxy in
                        Rectangle()
                            .fill(tint.gradient)
                            .frame(width: proxy.size.width * CGFloat(percent) / 100)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .padding(6)
                    if reading.status == .charging {
                        Image(systemName: "bolt.fill").font(.title).foregroundStyle(.primary)
                    }
                } else {
                    Image(systemName: reading.status == .absent ? "minus" : "questionmark")
                        .font(.title).foregroundStyle(.secondary)
                }
            }
            .frame(width: 118, height: 60)
            Capsule().fill(.secondary.opacity(0.5)).frame(width: 5, height: 19)
        }
    }
}
