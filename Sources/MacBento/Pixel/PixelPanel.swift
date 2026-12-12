/**
 * [INPUT]: 用户主动提交文本、点击取色或选中最近颜色。NSColorSampler 返回颜色或取消。
 * [OUTPUT]: PixelPanel 显示 sRGB 色块与三种可复制文本。仅在点击复制时写入系统剪贴板。
 * [POS]: Pixel 的系统边界。将取样转换为 sRGB 后交给 PixelColor，复用 PixelPalette 保留会话记录。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import AppKit
import SwiftUI

@MainActor
struct PixelPanel: View {
    @ObservedObject private var palette = PixelPalette.shared
    @State private var input = ""
    @State private var sampling = false
    @State private var error: String?
    @State private var copied: String?

    var body: some View {
        Form {
            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("屏幕取色").font(.headline)
                        Text("点击屏幕上的像素选色，按 Esc 取消。").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("取色…", systemImage: "eyedropper") { sample() }
                        .buttonStyle(.borderedProminent)
                        .disabled(sampling)
                }
                HStack {
                    TextField("输入色值", text: $input, prompt: Text("#007AFF 或 rgb(0, 122, 255)"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(convert)
                        .onChange(of: input) { error = nil }
                    Button("转换", action: convert).disabled(input.isEmpty)
                }
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
            }
            Section("sRGB · 每个通道 8 位") {
                if let color = palette.colors.first {
                    HStack(spacing: 20) {
                        swatch(color).frame(width: 104, height: 104)
                        VStack(spacing: 7) {
                            valueRow("HEX", color.hex)
                            Divider()
                            valueRow("RGB", color.rgb)
                            Divider()
                            valueRow("HSL", color.hsl)
                        }
                    }.padding(.vertical, 6)
                } else {
                    Label("取色或输入色值后，可在这里复制结果。", systemImage: "paintpalette")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 116)
                }
            }
            if !palette.colors.isEmpty {
                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 10)], spacing: 12) {
                        ForEach(palette.colors, id: \.self) { color in
                            Button { select(color) } label: {
                                VStack(spacing: 5) {
                                    swatch(color).frame(height: 40)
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
    }

    private func swatch(_ color: PixelColor) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return shape.fill(Color(.sRGB, red: Double(color.red) / 255, green: Double(color.green) / 255,
                                blue: Double(color.blue) / 255))
            .overlay(shape.strokeBorder(.primary.opacity(0.13)))
            .accessibilityHidden(true)
    }

    private func valueRow(_ label: String, _ text: String) -> some View {
        HStack(spacing: 10) {
            Text(label).foregroundStyle(.secondary).frame(width: 36, alignment: .leading)
            Text(text).font(.system(.body, design: .monospaced)).textSelection(.enabled)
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
