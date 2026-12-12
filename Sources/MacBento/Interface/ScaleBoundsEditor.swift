/**
 * [INPUT]: ScaleControls 传入当前屏幕和该屏的范围偏好。ScaleLimits 校验草稿并计算可用档位。
 * [OUTPUT]: ScaleBoundsEditor 编辑四个独立边界，预览保存后的档位数。暂停限制保留原值。
 * [POS]: 仅显式保存才改变滑块和快捷键，编辑时不切换模式，不改系统配置。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct ScaleBoundsEditor: View {
    let screen: DisplayInfo
    @Binding var data: Data?
    @State private var draft: ScaleLimits?
    private var saved: ScaleLimits { .decode(data) }
    private var value: ScaleLimits { draft ?? saved }

    var body: some View {
        DisclosureGroup {
            Toggle("启用范围限制", isOn: field(\.enabled))
            dimensions("最小", width: \.minWidth, height: \.minHeight)
            dimensions("最大", width: \.maxWidth, height: \.maxHeight)
            if let issue = value.issue {
                Label(issue, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            } else {
                let steps = value.filtered(screen.scaleSteps, current: screen.current)
                if steps.count < 2 {
                    Label("只剩当前模式。可放宽范围，或从分辨率列表选取。", systemImage: "info.circle")
                        .foregroundStyle(.secondary)
                } else {
                    LabeledContent("保存后可选 \(steps.count) 档") {
                        Text("\(steps[0].size) 至 \(steps[steps.count - 1].size)")
                            .monospacedDigit().foregroundStyle(.secondary)
                    }
                }
            }
            Text("按桌面尺寸筛选。留空表示不限。范围外的当前模式仍会显示。分辨率列表和收藏不受影响。")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("清除范围") { draft = ScaleLimits() }
                    .disabled(value.empty)
                Spacer()
                Button("撤销编辑") { draft = nil }.disabled(draft == nil)
                Button("保存范围") {
                    data = value.encoded
                    draft = nil
                }
                .disabled(value.issue != nil || value == saved || (value.empty && data == nil))
            }
        } label: {
            LabeledContent("滑块与快捷键范围") {
                Text(saved.active ? "已限制" : "不限").foregroundStyle(.secondary)
            }
        }
        .onChange(of: data) { draft = nil }
    }

    private func field<T>(_ path: WritableKeyPath<ScaleLimits, T>) -> Binding<T> {
        Binding(get: { value[keyPath: path] }, set: { newValue in
            var next = value
            next[keyPath: path] = newValue
            draft = next
        })
    }

    private func dimensions(_ title: String, width: WritableKeyPath<ScaleLimits, String>,
                            height: WritableKeyPath<ScaleLimits, String>) -> some View {
        LabeledContent(title + "桌面") {
            HStack(spacing: 8) {
                TextField("宽", text: field(width)).accessibilityLabel(title + "宽度")
                Text("×").foregroundStyle(.secondary)
                TextField("高", text: field(height)).accessibilityLabel(title + "高度")
            }
            .labelsHidden().textFieldStyle(.roundedBorder)
            .monospacedDigit().multilineTextAlignment(.center).frame(width: 212)
        }
    }
}
