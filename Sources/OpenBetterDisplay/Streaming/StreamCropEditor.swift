/**
 * [INPUT]: 只在用户打开面板时接收当前输出的一张缩略图
 * [OUTPUT]: StreamCropEditor 允许拖选或微调百分比，确认后返回原图选区
 * [POS]: 不启动采集，不持有视频帧。取消操作不影响已有播放
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct StreamCropEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var selection: StreamCrop
    let preview: CGImage?
    let apply: (StreamCrop?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("裁剪来源画面").font(.headline)
            Text(preview == nil ? "尚无画面。拖动选框，按比例设置原图选区。" : "在原图上拖动，选择要播放的区域。")
                .foregroundStyle(.secondary)
            canvas
            row("距左边", value: $selection.x, range: 0...0.99)
            row("距顶部", value: $selection.y, range: 0...0.99)
            row("选区宽度", value: $selection.width, range: 0.01...max(0.01, 1 - selection.x))
            row("选区高度", value: $selection.height, range: 0.01...max(0.01, 1 - selection.y))
            HStack {
                Button("选择全部") { selection = StreamCrop() }
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("应用") {
                    apply(selection == StreamCrop() ? nil : selection)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 540)
    }

    private var canvas: some View {
        let ratio = preview.map { CGFloat($0.width) / CGFloat($0.height) } ?? 16.0 / 9.0
        let width = min(500, ratio * 280)
        let height = width / ratio
        let rect = CGRect(x: selection.x * width, y: selection.y * height,
                          width: selection.width * width, height: selection.height * height)
        return ZStack(alignment: .topLeading) {
            if let preview {
                Image(decorative: preview, scale: 1).resizable()
            } else {
                Color.secondary.opacity(0.25)
            }
            Path { path in
                path.addRect(CGRect(x: 0, y: 0, width: width, height: height))
                path.addRect(rect)
            }
            .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
            Rectangle().strokeBorder(.tint, lineWidth: 2)
                .frame(width: rect.width, height: rect.height)
                .offset(x: rect.minX, y: rect.minY)
        }
        .frame(width: width, height: height)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 2).onChanged { drag in
            selection = .drag(from: drag.startLocation, to: drag.location,
                              in: CGSize(width: width, height: height))
        })
        .frame(maxWidth: .infinity)
    }

    private func row(_ label: String, value: Binding<CGFloat>, range: ClosedRange<CGFloat>) -> some View {
        HStack {
            Text(label).frame(width: 70, alignment: .leading)
            Slider(value: Binding(get: { value.wrappedValue }, set: {
                value.wrappedValue = $0
                selection.width = min(selection.width, 1 - selection.x)
                selection.height = min(selection.height, 1 - selection.y)
            }), in: range.lowerBound...max(range.upperBound, range.lowerBound + 0.01))
            .disabled(range.upperBound - range.lowerBound < 0.01)
            .accessibilityLabel(label)
            Text(Double(value.wrappedValue), format: .percent.precision(.fractionLength(0)))
                .monospacedDigit().frame(width: 48, alignment: .trailing)
        }
    }
}
