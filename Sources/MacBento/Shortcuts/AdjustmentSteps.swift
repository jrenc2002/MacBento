/**
 * [INPUT]: UserDefaults 分别保存总格数、标准步长和微调步长。缺省项沿用初始值。
 * [OUTPUT]: AdjustmentSteps 把每次按键移动的格数换算成全程比例。AdjustmentStepsSection 提供折叠编辑与还原。
 * [POS]: Shortcuts 共用一套取值边界。编辑器只写用户修改的项，读取时按总格数和标准步长依次收紧上限。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct AdjustmentSteps: Equatable {
    static let totalKey = "shortcuts.steps.total"
    static let standardKey = "shortcuts.steps.standard"
    static let fineKey = "shortcuts.steps.fine"
    static let totalRange = 2...1024

    let total: Int
    let standard: Int
    let fine: Int

    init(total: Int = 64, standard: Int = 4, fine: Int = 1) {
        self.total = min(Self.totalRange.upperBound, max(Self.totalRange.lowerBound, total))
        self.standard = min(self.total, max(1, standard))
        self.fine = min(self.standard, max(1, fine))
    }

    var standardFraction: Double { Double(standard) / Double(total) }
    var fineFraction: Double { Double(fine) / Double(total) }

    static func load(_ defaults: UserDefaults = .standard) -> Self {
        let initial = Self()
        return Self(total: defaults.object(forKey: totalKey) as? Int ?? initial.total,
                    standard: defaults.object(forKey: standardKey) as? Int ?? initial.standard,
                    fine: defaults.object(forKey: fineKey) as? Int ?? initial.fine)
    }
}

// MARK: - 保存独立偏好。缩小总格数只限制生效值，重新增大后仍沿用原步长。
struct AdjustmentStepsSection: View {
    @AppStorage(AdjustmentSteps.totalKey) private var total: Int?
    @AppStorage(AdjustmentSteps.standardKey) private var standard: Int?
    @AppStorage(AdjustmentSteps.fineKey) private var fine: Int?

    var body: some View {
        let initial = AdjustmentSteps()
        let steps = AdjustmentSteps(total: total ?? initial.total, standard: standard ?? initial.standard,
                                    fine: fine ?? initial.fine)
        Section {
            DisclosureGroup {
                StepField(title: "总格数", stored: $total, value: steps.total, range: AdjustmentSteps.totalRange)
                StepField(title: "标准步长", stored: $standard, value: steps.standard, range: 1...steps.total)
                StepField(title: "微调步长", stored: $fine, value: steps.fine, range: 1...steps.standard)
                HStack {
                    Text("每次按键移动指定格数。清空单项可恢复默认值。")
                        .font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("还原默认值") {
                        total = nil
                        standard = nil
                        fine = nil
                    }
                    .disabled(total == nil && standard == nil && fine == nil)
                }
            } label: {
                LabeledContent("调节步长") {
                    Text("标准 \(percent(steps.standardFraction)) · 微调 \(percent(steps.fineFraction))")
                        .monospacedDigit().foregroundStyle(.secondary)
                }
            }
        }
    }

    private func percent(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0...4)))
    }
}

// MARK: - 输入多位数时保留草稿，回车或移开焦点后校正范围。
private struct StepField: View {
    let title: String
    @Binding var stored: Int?
    let value: Int
    let range: ClosedRange<Int>
    @State private var draft: String?
    @FocusState private var focused: Bool

    var body: some View {
        LabeledContent(title) {
            Text("\(range.lowerBound)–\(range.upperBound)")
                .font(.callout).foregroundStyle(.secondary).monospacedDigit()
            TextField(title, text: Binding(
                get: { draft ?? (stored == nil ? "" : String(value)) },
                set: { draft = $0 }
            ), prompt: Text(String(value)))
            .labelsHidden()
            .multilineTextAlignment(.trailing)
            .textFieldStyle(.roundedBorder)
            .frame(width: 72)
            .focused($focused)
            .onSubmit { commit() }
            .onChange(of: focused) { if !focused { commit() } }
            .onChange(of: stored) { draft = nil }
            .onExitCommand {
                draft = nil
                focused = false
            }
            .onDisappear { commit() }
            Stepper(title, value: Binding(get: { value }, set: { next in
                draft = nil
                stored = next
            }), in: range)
            .labelsHidden()
            .accessibilityValue(Text(String(value)))
        }
    }

    private func commit() {
        guard let text = draft?.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        draft = nil
        if text.isEmpty {
            stored = nil
        } else if let count = Int(text) {
            stored = min(range.upperBound, max(range.lowerBound, count))
        }
    }
}
