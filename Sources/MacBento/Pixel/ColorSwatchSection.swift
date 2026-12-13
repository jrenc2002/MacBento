/**
 * [INPUT]: PixelPanel 提供当前色与统一的选色回调。ColorSwatchStore 只在本节显示后读取。
 * [OUTPUT]: ColorSwatchSection 显示命名框和常用色。用户点选后才写入最近记录，删除前核对名称和色值。
 * [POS]: Pixel 的页面状态。离页清空临时名称、待删项和色板副本。异常存档只允许重读。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct ColorSwatchSection: View {
    let store: ColorSwatchStore
    let current: PixelColor?
    let select: (PixelColor) -> Void

    @State private var entries: [ColorSwatch] = []
    @State private var name = ""
    @State private var pending: ColorSwatch?
    @State private var error: String?
    @State private var unreadable = false

    var body: some View {
        Section {
            if let current, !unreadable {
                HStack {
                    current.swatch.frame(width: 26, height: 26)
                    TextField("颜色名称", text: $name, prompt: Text("为 \(current.hex) 命名"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: name) { error = nil }
                        .onSubmit { save(current) }
                    Button("保存", systemImage: "plus") { save(current) }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            if let error {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    if unreadable { Button("重新读取") { load() } }
                }
            }
            if !entries.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 16)], spacing: 14) {
                    ForEach(entries) { entry in
                        HStack(spacing: 6) {
                            Button { select(entry.color) } label: {
                                HStack {
                                    entry.color.swatch.frame(width: 36, height: 36)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(entry.name).lineLimit(1)
                                        Text(entry.color.hex).font(.system(.caption, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 0)
                                }.contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("选用 \(entry.name) · \(entry.color.hex)")
                            Button { pending = entry } label: { Image(systemName: "trash") }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("删除\(entry.name)")
                                .help("删除\(entry.name)")
                        }
                    }
                }.padding(.vertical, 4)
            } else if current == nil && !unreadable {
                Label("取色或输入色值后，可命名保存。", systemImage: "star").foregroundStyle(.secondary)
            }
        } header: {
            Text("常用颜色")
        } footer: {
            Text("仅在本机保存已命名的颜色。清除最近使用不会删除常用颜色。")
        }
        .onAppear { load() }
        .onDisappear {
            entries = []
            pending = nil
            name = ""
            error = nil
            unreadable = false
        }
        .confirmationDialog("删除常用颜色？", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        ), titleVisibility: .visible, presenting: pending) { entry in
            Button("删除“\(entry.name)” · \(entry.color.hex)", role: .destructive) {
                do {
                    entries = try store.remove(entry)
                    error = nil
                } catch { load(message: error.localizedDescription) }
            }
            Button("取消", role: .cancel) {}
        }
    }

    private func load(message: String? = nil) {
        do {
            entries = try store.read()
            unreadable = false
            error = message
        } catch {
            entries = []
            unreadable = true
            self.error = error.localizedDescription
        }
    }

    private func save(_ color: PixelColor) {
        do {
            entries = try store.save(ColorSwatch(name: name, color: color))
            name = ""
            error = nil
        } catch { load(message: error.localizedDescription) }
    }
}
