/**
 * [INPUT]: DisplayHardware 异步读取硬件亮度，DisplayInfo 提供目标身份。
 * [OUTPUT]: HardwareBrightness 在设备支持时显示滑块，拖动结束后才写入硬件。
 * [POS]: 概览与菜单共用轻量读数。读写失败不影响独立的软件调光。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct HardwareBrightness: View {
    let screen: DisplayInfo
    @State private var level: Double?
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        Group {
            if let level {
                LabeledContent("硬件亮度") {
                    HStack(spacing: 10) {
                        Image(systemName: "sun.min").foregroundStyle(.secondary)
                        Slider(value: Binding(get: { self.level ?? level }, set: { self.level = $0 }),
                               onEditingChanged: { editing in if !editing { save() } })
                            .accessibilityLabel("硬件亮度").disabled(saving)
                        Image(systemName: "sun.max.fill").foregroundStyle(.secondary)
                        Text(level.formatted(.percent.precision(.fractionLength(0))))
                            .monospacedDigit().frame(width: 42, alignment: .trailing)
                    }.frame(maxWidth: 345)
                }
            }
            if let error { Text(error).foregroundStyle(.red).font(.caption) }
        }
        .task(id: screen.uuid) { level = try? await DisplayHardware.brightness(for: screen.id) }
    }

    private func save() {
        guard let level, !saving, DisplayCatalog.identity(screen.id) == screen.uuid else { return }
        saving = true
        error = nil
        Task {
            defer { saving = false }
            do { try await DisplayHardware.setBrightness(level, for: screen.id) }
            catch {
                self.error = error.localizedDescription
                self.level = try? await DisplayHardware.brightness(for: screen.id)
            }
        }
    }
}
