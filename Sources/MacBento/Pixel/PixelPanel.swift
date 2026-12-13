/**
 * [INPUT]: 手填色值、最近使用和常用颜色共用选色入口。NSColorSampler 和 ImagePaletteSection 提供屏幕与图片颜色。
 * [OUTPUT]: PixelPanel 展示 sRGB 色块、可复制的色值与代码和文字对比度。ColorSwatchSection 接收当前色。
 * [POS]: Pixel 的系统边界。仅点按复制才写剪贴板。清除最近记录不删除常用色，离页清空图片。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import SwiftUI

extension PixelColor {
    var paint: Color {
        Color(.sRGB, red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255)
    }

    var swatch: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return shape.fill(paint)
            .overlay(shape.strokeBorder(.primary.opacity(0.13)))
            .accessibilityHidden(true)
    }
}

@MainActor
struct PixelPanel: View {
    let swatchStore: ColorSwatchStore
    @ObservedObject private var palette = PixelPalette.shared
    @StateObject private var image = ImagePaletteSession()
    @State private var checking = false
    @State private var contrast = PixelContrast(recent: PixelPalette.shared.colors)
    @State private var input = ""
    @State private var sampling = false
    @State private var error: String?
    @State private var copied: String?
    @State private var format = PixelColor.CodeFormat.css

    init(swatchStore: ColorSwatchStore = .init()) {
        self.swatchStore = swatchStore
    }

    var body: some View {
        Form {
            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("屏幕取色").font(.headline)
                        Text("点击屏幕上的像素选色，按 Esc 取消。").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(checking ? "取\(contrast.target.rawValue)色…" : "取色…",
                           systemImage: "eyedropper") { sample() }
                        .buttonStyle(.borderedProminent)
                        .disabled(sampling)
                }
                HStack {
                    TextField("输入色值", text: $input, prompt: Text("#007AFF 或 rgb(0, 122, 255)"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(convert)
                        .onChange(of: input) { error = nil }
                    Button(checking ? "设为\(contrast.target.rawValue)" : "转换", action: convert)
                        .disabled(input.isEmpty)
                }
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
            }
            ImagePaletteSection(session: image, select: select)
            Section {
                DisclosureGroup("文字对比度 · WCAG 2.2", isExpanded: $checking) {
                    if checking { contrastCheck }
                }
            }
            Section("sRGB · 每个通道 8 位") {
                if let color = palette.colors.first {
                    HStack(spacing: 20) {
                        color.swatch.frame(width: 104, height: 104)
                        VStack(spacing: 7) {
                            valueRow("HEX", color.hex)
                            Divider()
                            valueRow("RGB", color.rgb)
                            Divider()
                            valueRow("HSL", color.hsl)
                        }
                    }.padding(.vertical, 6)
                    HStack(spacing: 10) {
                        Picker("代码格式", selection: $format) {
                            ForEach(PixelColor.CodeFormat.allCases, id: \.self) { item in
                                Text(item.rawValue).tag(item)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 104)
                        .onChange(of: format) { copied = nil }
                        copyValue(format.rawValue, color.code(format))
                    }
                } else {
                    Label("取色或输入色值后，可在这里复制结果。", systemImage: "paintpalette")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 116)
                }
            }
            ColorSwatchSection(store: swatchStore, current: palette.colors.first, select: select)
            if !palette.colors.isEmpty {
                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 10)], spacing: 12) {
                        ForEach(palette.colors, id: \.self) { color in
                            Button { select(color) } label: {
                                VStack(spacing: 5) {
                                    color.swatch.frame(height: 40)
                                    Text(color.hex).font(.system(.caption, design: .monospaced))
                                }.contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("选用 \(color.hex)")
                        }
                    }.padding(.vertical, 6)
                } header: {
                    HStack {
                        Text("最近使用")
                        Spacer()
                        Button("全部清除") {
                            palette.clear()
                            contrast = PixelContrast()
                            input = ""
                            copied = nil
                            error = nil
                        }.buttonStyle(.link)
                    }
                } footer: {
                    Text("本次运行最多保留 12 个颜色。退出应用后自动清除。")
                }
            }
        }
        .formStyle(.grouped)
        .onDisappear { image.clear() }
    }

    // MARK: - 所有选色入口共用前景与背景。交换只改变预览，不改动取色记录。
    private var contrastCheck: some View {
        let ratio = contrast.ratio
        let displayed = (ratio * 100).rounded(.down) / 100
        return VStack(alignment: .leading, spacing: 12) {
            Text(palette.colors.isEmpty
                 ? "当前为黑白示例。先选前景或背景，再取色或输入色值。"
                 : "先选前景或背景，再取色、输入色值或点选色块。")
                .foregroundStyle(.secondary)
            HStack {
                Picker("写入位置", selection: $contrast.target) {
                    Text("前景 \(contrast.foreground.hex)").tag(PixelContrast.Target.foreground)
                    Text("背景 \(contrast.background.hex)").tag(PixelContrast.Target.background)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Button("交换", systemImage: "arrow.left.arrow.right") { contrast.swapColors() }
                    .help("交换前景和背景")
            }
            HStack(spacing: 20) {
                VStack(spacing: 4) {
                    Text("山海之间 · Aa").font(.system(size: 20, weight: .bold))
                    Text("普通文本 0123456789").font(.system(size: 13))
                }
                .foregroundStyle(contrast.foreground.paint)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
                .background(contrast.background.paint, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.primary.opacity(0.13)))
                VStack(alignment: .trailing, spacing: 3) {
                    Text("对比度").foregroundStyle(.secondary)
                    Text("\(displayed, format: .number.precision(.fractionLength(2))) ∶ 1")
                        .font(.title2.weight(.semibold)).monospacedDigit()
                }
            }
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                GridRow {
                    Text("普通文本")
                    verdict(.regularAA, ratio: ratio)
                    verdict(.regularAAA, ratio: ratio)
                }
                GridRow {
                    Text("大文本")
                    verdict(.largeAA, ratio: ratio)
                    verdict(.largeAAA, ratio: ratio)
                }
            }
            Text("大文本为至少 18 pt，或至少 14 pt 的粗体。中文按等效字号判断。\n显示值向下保留两位小数。判定使用原始比值。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.padding(.vertical, 6)
    }

    private func verdict(_ rule: TextContrastRule, ratio: Double) -> some View {
        let passes = rule.passes(ratio)
        let level = rule == .regularAA || rule == .largeAA ? "AA" : "AAA"
        return HStack(spacing: 4) {
            Image(systemName: passes ? "checkmark.circle.fill" : "xmark.circle")
                .foregroundStyle(passes ? Color.green : Color.secondary)
                .accessibilityHidden(true)
            Text("\(level) ≥ \(rule.minimum, format: .number) ∶ 1")
            Text(passes ? "通过" : "未通过").fontWeight(.medium)
        }.accessibilityElement(children: .combine)
    }

    private func valueRow(_ label: String, _ text: String) -> some View {
        HStack(spacing: 10) {
            Text(label).foregroundStyle(.secondary).frame(width: 36, alignment: .leading)
            copyValue(label, text)
        }
    }

    private func copyValue(_ label: String, _ text: String) -> some View {
        HStack(spacing: 10) {
            Text(text).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button {
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                let success = pasteboard.setString(text, forType: .string)
                copied = success ? label : nil
                error = success ? nil : "无法写入剪贴板。"
            } label: {
                Image(systemName: copied == label ? "checkmark" : "doc.on.doc").frame(width: 18)
            }
            .accessibilityLabel("复制 \(label)")
            .help("复制 \(label)")
        }
    }

    private func select(_ color: PixelColor) {
        palette.select(color)
        if checking { contrast.select(color) }
        else { contrast = PixelContrast(recent: palette.colors) }
        input = color.hex
        copied = nil
        error = nil
    }

    private func convert() {
        guard let color = PixelColor(input) else {
            error = "请输入 3 位或 6 位十六进制数，或 3 个 0 到 255 的 RGB 整数。"
            return
        }
        select(color)
    }

    private func sample() {
        guard !sampling else { return }
        sampling = true
        Task {
            defer { sampling = false }
            guard let picked = await NSColorSampler().sample() else { return }
            guard let rgb = picked.usingColorSpace(.sRGB),
                  let color = PixelColor(sRGBRed: rgb.redComponent, green: rgb.greenComponent,
                                         blue: rgb.blueComponent) else {
                error = "无法把选中的颜色转换为 sRGB。"
                return
            }
            select(color)
        }
    }
}
