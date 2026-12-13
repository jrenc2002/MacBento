/**
 * [INPUT]: BatteryPanel 提供当前会话的可选历史和开合动作。BatteryTrend 按各自缺测点拆分电量与功率。
 * [OUTPUT]: BatteryTrendControls 按实际间隔绘制两条曲线。显示采样时长、当前值与方向，向辅助功能报告各自范围。
 * [POS]: Power 无状态视图。复用活动监控的 Canvas 绘图方式，不启动计时器或硬件查询。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct BatteryTrendControls: View {
    let history: BatteryTrend?
    let toggle: () -> Void

    var body: some View {
        Section {
            HStack {
                Label("电池趋势", systemImage: "chart.xyaxis.line")
                Spacer()
                if let history {
                    let seconds = history.span.components.seconds
                    Text("已采样 \(seconds / 60) 分 \(seconds % 60) 秒")
                        .foregroundStyle(.secondary).monospacedDigit()
                }
                Button(history == nil ? "展开" : "收起", action: toggle)
                    .accessibilityLabel(history == nil ? "展开电池趋势" : "收起并清空电池趋势")
            }
            if let history {
                BatteryTrendChart(history: history)
            }
        } footer: {
            if history != nil {
                Text("每 10 秒采样，保留最近 10 分钟。正值为充电，负值为放电。缺测处留空。收起或隐藏窗口后清空。")
            }
        }
    }
}

private struct BatteryTrendChart: View {
    let history: BatteryTrend

    var body: some View {
        VStack(spacing: 12) {
            series(\.percent, title: "剩余电量", tint: .green)
            series(\.watts, title: "电池功率估算", tint: .blue)
        }
        .padding(.vertical, 4)
    }

    private func series(_ key: KeyPath<BatteryTrend.Point, Double?>, title: String, tint: Color) -> some View {
        let power = key == \.watts
        let values = history.points.compactMap { $0[keyPath: key] }
        let current = history.points.last?[keyPath: key]
        let label = current.map { value -> String in
            if !power { return "\(Int(value))%" }
            let direction = value > 0 ? "充电" : value < 0 ? "放电" : "无电流"
            return direction + " " + abs(value).formatted(.number.precision(.fractionLength(2))) + " W"
        } ?? "未提供"
        let low = values.min() ?? 0
        let high = values.max() ?? 0
        let bound = max(1, ceil(max(abs(low), abs(high))))
        // 电量按当前范围留出一个百分点。功率零线始终居中，正负两侧同一比例。
        let bottom = power ? -bound : max(0, low - 1)
        let top = power ? bound : min(100, high + 1)
        let unit = power ? " W" : "%"
        let speak = low.formatted() + unit + " 至 " + high.formatted() + unit
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.callout).foregroundStyle(.secondary)
                Text(label)
                    .font(.system(.headline, design: .rounded))
                    .monospacedDigit()
            }
            .frame(width: 124, alignment: .leading)
            .lineLimit(1).minimumScaleFactor(0.8)
            if values.isEmpty {
                Text("暂无有效读数").font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            } else {
                curve(key, bounds: bottom...top, tint: tint)
                VStack(alignment: .trailing) {
                    Text("\(Int(top))" + unit)
                    Spacer()
                    Text("\(Int(bottom))" + unit)
                }
                .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                .frame(minWidth: 42, alignment: .trailing)
            }
        }
        .frame(height: 52)
        .padding(.vertical, 8).padding(.horizontal, 12)
        .background(tint.opacity(0.075), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(values.isEmpty ? label : "\(label)，采样范围 \(speak)")
    }

    private func curve(_ key: KeyPath<BatteryTrend.Point, Double?>, bounds: ClosedRange<Double>, tint: Color) -> some View {
        Canvas { context, size in
            guard let first = history.points.first else { return }
            let plot = CGRect(origin: .zero, size: size).insetBy(dx: 4, dy: 4)
            guard !plot.isEmpty else { return }
            if key == \.watts {
                var zero = Path()
                zero.move(to: CGPoint(x: plot.minX, y: plot.midY))
                zero.addLine(to: CGPoint(x: plot.maxX, y: plot.midY))
                context.stroke(zero, with: .color(.secondary.opacity(0.55)), style: StrokeStyle(dash: [3, 3]))
            }
            let span = history.span
            for segment in history.segments(key) {
                var path = Path()
                for sample in segment {
                    guard let value = sample[keyPath: key] else { continue }
                    let fraction = span == .zero ? 1 : (sample.at - first.at) / span
                    let level = (value - bounds.lowerBound) / (bounds.upperBound - bounds.lowerBound)
                    let point = CGPoint(x: plot.minX + fraction * plot.width, y: plot.maxY - level * plot.height)
                    if path.isEmpty { path.move(to: point) } else { path.addLine(to: point) }
                }
                context.stroke(path, with: .color(tint), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                if let point = path.currentPoint {
                    let marker = CGRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6)
                    context.fill(Path(ellipseIn: marker), with: .color(tint))
                }
            }
        }
    }
}
