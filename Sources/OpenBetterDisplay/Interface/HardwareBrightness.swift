/**
 * [INPUT]: DisplayHardware 异步读取硬件亮度，Workspace 分发组写入和快捷键变更，DisplayInfo 提供目标身份。
 * [OUTPUT]: HardwareBrightness 先显示读取状态，再按能力显示滑块，拖动结束后才写入硬件。
 * [POS]: 概览与菜单共用轻量读数。读写失败不影响独立的软件调光。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct HardwareBrightness: View {
    @EnvironmentObject private var workspace: Workspace
    let screen: DisplayInfo
    @State private var level: Double?
    @State private var saving = false
    @State private var dragging = false
    @State private var refresh = 0
    private struct Request: Equatable {
        let uuid: String
        let revision: Int
    }
    @State private var error: String?

    @State private var loading = true

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent("硬件亮度") {
                if let level {
                    HStack(spacing: 10) {
                        Image(systemName: "sun.min").foregroundStyle(.secondary)
                        Slider(value: Binding(get: { self.level ?? level }, set: { self.level = $0 }),
                               onEditingChanged: { editing in
                                   dragging = editing
                                   if !editing { save() }
                               })
                            .accessibilityLabel("硬件亮度").disabled(saving)
                        Image(systemName: "sun.max.fill").foregroundStyle(.secondary)
                        Text(level.formatted(.percent.precision(.fractionLength(0))))
                            .monospacedDigit().frame(width: 42, alignment: .trailing)
                    }.frame(maxWidth: 345)
                } else {
                    Text(loading ? "正在读取…" : "设备未返回亮度").foregroundStyle(.secondary)
                }
            }
            if let error { Text(error).foregroundStyle(.red).font(.caption) }
        }
        .onReceive(workspace.backlightChanges) { id in
            if id == screen.id && !dragging { refresh += 1 }
        }
        .task(id: Request(uuid: screen.uuid, revision: refresh)) {
            loading = true
            let value = try? await DisplayHardware.brightness(for: screen.id)
            guard !Task.isCancelled else { return }
            if !dragging { level = value }
            loading = false
        }
    }

    private func save() {
        guard let level, !saving, DisplayCatalog.identity(screen.id) == screen.uuid else { return }
        saving = true
        error = nil
        Task {
            defer { saving = false }
            do { try await workspace.setLevel(level, feature: .brightness, on: screen.id) }
            catch {
                self.error = error.localizedDescription
                self.level = try? await DisplayHardware.brightness(for: screen.id)
            }
        }
    }
}
