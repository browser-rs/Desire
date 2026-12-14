import SwiftUI

/// 回复多候选对比（v0.9.23 ②-1）：两版并排、行级 diff 着色、可切换「用这版」。
///
/// 纯渲染：候选列表与选择动作都由调用方（面板）传入——sheet 不持有 store，
/// 也不做持久化；「再生成」也只是一个回调（只在最后一轮可用，由面板判定）。
struct AgentVariantCompareSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent

    let variants: [AnswerVariant]
    /// 当前正文对应的那一版（没有捕获过的"合成项"不在 `variants` 里 → nil）。
    let activeID: UUID?
    /// 「再生成」：面板侧决定是否允许（只有最后一轮）。
    var onRegenerate: (() -> Void)? = nil
    /// 选一版：面板切正文并落盘。
    var onSelect: ((UUID) -> Void)? = nil

    @State private var leftID: UUID?
    @State private var rightID: UUID?

    private var left: AnswerVariant? { variants.first { $0.id == leftID } }
    private var right: AnswerVariant? { variants.first { $0.id == rightID } }

    private var diff: AnswerDiff.Result? {
        guard let left, let right else { return nil }
        return AnswerDiff.diff(before: left.content, after: right.content)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(String(localized: "Compare answers"))
                    .font(.system(size: 13, weight: .semibold))
                if let diff, diff.hasChanges {
                    Text("+\(diff.added)")
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(.green)
                    Text("−\(diff.removed)")
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(.red)
                } else if diff != nil {
                    Text(String(localized: "Identical"))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
                Spacer()
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()

            if variants.count < 2 {
                Text(String(localized: "Regenerate once to collect a second answer, then compare them here."))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(alignment: .top, spacing: 8) {
                    pane(isRight: false)
                    Button {
                        swap(&leftID, &rightID)
                    } label: {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "Swap sides"))
                    .padding(.top, 6)
                    pane(isRight: true)
                }
                .padding(12)
            }

            Divider()

            HStack(spacing: 10) {
                Text(String(localized: "Switching does not call the model — the selected answer is what the next turn sees."))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                Spacer()
                if let onRegenerate {
                    Button(String(localized: "Regenerate")) {
                        onRegenerate()
                        dismiss()
                    }
                    .font(.system(size: 11))
                }
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .font(.system(size: 11))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .frame(minWidth: 820, idealWidth: 900, minHeight: 560)
        .onAppear(perform: pickPair)
        .onChange(of: variants) { _, _ in pickPair() }
    }

    // MARK: - 单侧面板

    private func variant(isRight: Bool) -> AnswerVariant? {
        isRight ? right : left
    }

    @ViewBuilder
    private func pane(isRight: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Picker(selection: isRight ? $rightID : $leftID) {
                    ForEach(Array(variants.enumerated()), id: \.element.id) { index, variant in
                        Text("v\(index + 1)")
                            .tag(Optional(variant.id))
                    }
                } label: {
                    EmptyView()
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
                if let variant = variant(isRight: isRight) {
                    if let model = variant.model, !model.isEmpty {
                        Text(model)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer(minLength: 6)
                    if variant.id == activeID {
                        Text(String(localized: "Showing"))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(appAccent)
                    } else if let onSelect {
                        Button(String(localized: "Use")) {
                            onSelect(variant.id)
                            dismiss()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(appAccent)
                    }
                } else {
                    Spacer()
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)

            Divider()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(rows(isRight: isRight).enumerated()), id: \.offset) { _, row in
                        Text(row.kind == .omitted ? "…" : (row.text.isEmpty ? " " : row.text))
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(row.kind == .omitted ? .tertiary : .primary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 1)
                            .background(rowFill(row.kind))
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.5))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color(nsColor: .separatorColor).opacity(0.35), lineWidth: 0.5)
        )
    }

    /// 行级 diff 的左右分栏：左 = before（same + removed），右 = after（same + added）。
    /// LCS 行序不保证左右行号对齐——这里只标"哪边增、哪边删"，不做并排对齐。
    private func rows(isRight: Bool) -> [AnswerDiff.Row] {
        guard let diff else { return [] }
        return diff.rows.filter { row in
            switch row.kind {
            case .same, .omitted: return true
            case .removed: return !isRight
            case .added: return isRight
            }
        }
    }

    private func rowFill(_ kind: AnswerDiff.Kind) -> Color {
        switch kind {
        case .removed: return Color.red.opacity(0.12)
        case .added: return Color.green.opacity(0.14)
        case .same, .omitted: return .clear
        }
    }

    private func pickPair() {
        guard !variants.isEmpty else { return }
        let active = variants.first { $0.id == activeID }
        leftID = (active ?? variants.first)?.id
        rightID = variants.last { $0.id != leftID }?.id ?? variants.first?.id
    }
}
