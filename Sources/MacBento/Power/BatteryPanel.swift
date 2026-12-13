/**
 * [INPUT]: WindowVisibility 报告可见性。BatteryAlerts 和 AwakeSession 分别提供电量事件和防休眠状态。ProcessInfo 提供系统状态。BatteryDetail 与 BatteryTrendSession 共用当次电量。SleepAssertionControls 独立请求进程列表。CECPowerRules 列出可取消的电视联动。
 * [OUTPUT]: BatteryPanel 嵌入按需趋势、电量提醒、防休眠设置和请求列表。分开系统健康状况和带时间的驱动读数。
 * [POS]: Power 原生详情页。隐藏或离页时停止采样，清空趋势、详情与请求列表。仅已开启的提醒保留电源事件源。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

@MainActor
struct BatteryPanel: View {
    @ObservedObject private var alerts: BatteryAlerts
    private let awake: AwakeSession

    init() { self.init(alerts: .shared, awake: .shared) }

    init(alerts: BatteryAlerts, awake: AwakeSession) {
        self.alerts = alerts
        self.awake = awake
    }

    @State private var visible = false
    @StateObject private var trend = BatteryTrendSession()
    private var reading: BatterySnapshot { alerts.reading }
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
                if visible && !alerts.listening {
                    Label("无法监听电量变化，自动提醒暂停。请点刷新重试。", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            }

            if visible && reading.hasBattery {
                BatteryTrendControls(history: trend.history, toggle: toggleTrend)
            }
            if reading.hasBattery || !alerts.enabled.isEmpty {
                BatteryAlertControls(alerts: alerts)
            }
            AwakeControls(session: awake)
            if visible { SleepAssertionControls() }
            if let session = CECPowerSession.current { CECPowerRules(session: session) }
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
        .background(WindowVisibility(change: setVisible))
        .onDisappear { setVisible(false) }
        .onChange(of: reading.hasBattery) { _, present in
            if !present {
                trend.stop()
                detail = nil
            }
        }
        .background {
            if visible {
                Color.clear
                    .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
                        lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
                    }
                    .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)) { _ in
                        thermalState = ProcessInfo.processInfo.thermalState
                    }
            }
        }
    }

    // MARK: - 窗口最小化或完全遮挡时，提醒独自决定是否需要保留电源订阅。
    private func setVisible(_ value: Bool) {
        guard visible != value else { return }
        visible = value
        alerts.setVisible(value)
        if value {
            refreshDetails()
        } else {
            trend.stop()
            detail = nil
            lowPowerMode = nil
            thermalState = nil
        }
    }

    private func refresh() {
        guard visible else { return }
        alerts.refresh()
        refreshDetails()
    }

    private func refreshDetails() {
        detail = BatteryDetail.read(for: reading)
        lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        thermalState = ProcessInfo.processInfo.thermalState
    }

    // 同一次驱动读数也更新下方详情。采样任务只持有电量来源与详情绑定，不持有页面。
    private func toggleTrend() {
        guard visible, reading.hasBattery, trend.history == nil else { trend.stop(); return }
        trend.start { [alerts, details = $detail] in
            alerts.refresh()
            let snapshot = alerts.reading
            guard snapshot.hasBattery else { return nil }
            let current = BatteryDetail.read(for: snapshot)
            details.wrappedValue = current
            return BatteryTrend.Point(percent: snapshot.percent, detail: current)
        }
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

// MARK: - 调整阈值不触发授权。只有单独开启提醒才会询问。
@MainActor
struct BatteryAlertControls: View {
    @ObservedObject var alerts: BatteryAlerts

    var body: some View {
        Section {
            alert(.low, "电池供电时降至", "battery.25percent")
            alert(.high, "接通电源时充至", "battery.100percent.bolt")
            if let error = alerts.error {
                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
        } header: {
            Text("电量提醒")
        } footer: {
            Text("开启后，MacBento 运行期间在电量达到设定值时发送系统通知。启动或修改设置时不补发。提醒不会停止充电。")
        }
        .disabled(alerts.requesting)
    }

    private func alert(_ kind: BatteryAlert, _ title: String, _ symbol: String) -> some View {
        HStack(spacing: 16) {
            Label(title, systemImage: symbol).fixedSize()
            Spacer()
            // 表单中的步进器会为内嵌标签预留整行。百分数独立排版，朗读仍由步进器负责。
            let percent = "\(alerts.threshold(kind))%"
            Text(percent).monospacedDigit().accessibilityHidden(true)
            Stepper(title, value: Binding(get: { alerts.threshold(kind) },
                                          set: { alerts.setThreshold($0, for: kind) }), in: kind.limits)
                .labelsHidden().fixedSize()
                .accessibilityLabel(title + "的电量")
                .accessibilityValue(percent)
            Toggle(title + "时提醒", isOn: Binding(get: { alerts.enabled.contains(kind) }, set: { value in
                Task { await alerts.setEnabled(value, for: kind) }
            }))
            .toggleStyle(.switch).labelsHidden()
        }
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
