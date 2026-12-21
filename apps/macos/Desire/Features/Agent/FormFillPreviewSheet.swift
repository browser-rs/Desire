import SwiftUI

/// 表单填写预览（v0.9.5 件 3-1）：逐项展示「字段 → 当前值 → 将写入值」，
/// 可开关/改值；应用后原地可撤销一次。所有写入都在 Store 里完成，这里只渲染。
struct FormFillPreviewSheet: View {
    @ObservedObject var store: FormFillPreviewStore

    private struct RowState {
        var enabled: Bool
        var value: String
        var checked: Bool
    }

    @State private var rowStates: [String: RowState] = [:]
    @State private var status: String?
    @State private var busy = false

    private var draft: FormFillPreviewCore.Draft? { store.draft }

    var body: some View {
        DesireSheetScaffold(
            icon: "rectangle.and.pencil.and.ellipsis",
            title: String(localized: "Review Form Fill"),
            subtitle: draft?.pageURL ?? "",
            width: 740,
            height: 600,
            actions: {
                Button(String(localized: "Close")) { store.dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            },
            content: {
                if let draft {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(draft.rows) { row in
                            rowView(row)
                        }
                    }
                } else {
                    DesireSheetEmptyState(
                        symbol: "rectangle.and.pencil.and.ellipsis",
                        title: String(localized: "No form preview."))
                }
            },
            footer: {
                HStack(spacing: 8) {
                    if let status {
                        Text(status)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    if store.isApplied {
                        Button(String(localized: "Undo This Fill")) {
                            Task {
                                busy = true
                                let outcome = await store.undo()
                                status = outcome.message
                                busy = false
                                if outcome.ok {
                                    seedRows()
                                }
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(busy)
                    }
                    Button(String(localized: "Cancel")) {
                        store.dismiss()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(busy)
                    Button(String(localized: "Apply")) {
                        Task { await apply() }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(busy || draft == nil)
                }
            }
        )
        .onAppear(perform: seedRows)
        .onChange(of: draft?.id) { _, _ in seedRows() }
    }
    private func rowView(_ row: FormFillPreviewCore.Row) -> some View {
        let state = rowStates[row.id] ?? RowState(enabled: row.enabled,
                                                  value: row.suggestedValue,
                                                  checked: row.suggestedChecked ?? row.field.checked)
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Toggle("", isOn: Binding(
                    get: { rowStates[row.id]?.enabled ?? row.enabled },
                    set: { setEnabled(row, $0) }
                ))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .disabled(row.issue == .sensitive || row.issue == .disabled)

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(row.field.label.isEmpty ? row.field.name : row.field.label)
                            .font(.system(size: 11.5, weight: .medium))
                            .lineLimit(1)
                        if row.source == .memory {
                            Text("from previous step")
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.primary.opacity(0.07)))
                        }
                    }
                    Text(currentText(row))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                if let issue = row.issue {
                    Text(issueText(issue))
                        .font(.system(size: 9))
                        .foregroundStyle(issue == .sensitive ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                }
            }
            HStack(spacing: 8) {
                if row.field.kind == .checkbox || row.field.kind == .radio {
                    Toggle("Checked", isOn: Binding(
                        get: { rowStates[row.id]?.checked ?? state.checked },
                        set: { setChecked(row, $0) }
                    ))
                    .toggleStyle(.checkbox)
                    .font(.system(size: 10.5))
                    .disabled(row.issue != nil)
                } else if row.issue == nil {
                    TextField("New value", text: Binding(
                        get: { rowStates[row.id]?.value ?? state.value },
                        set: { setValue(row, $0) }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11))
                }
                if row.field.kind == .select, !row.field.options.isEmpty {
                    Text(row.field.options.prefix(6)
                        .map { $0.label.isEmpty ? $0.value : $0.label }
                        .joined(separator: " · "))
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            .padding(.leading, 24)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(row.issue == nil ? Color.primary.opacity(0.03) : Color.primary.opacity(0.015)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.05), lineWidth: 0.5))
    }

    private func currentText(_ row: FormFillPreviewCore.Row) -> String {
        let current = (row.field.kind == .checkbox || row.field.kind == .radio)
            ? (row.field.checked ? String(localized: "checked") : String(localized: "unchecked"))
            : (row.field.value.isEmpty ? String(localized: "(empty)") : row.field.value)
        return String(format: String(localized: "Current: %@"), current)
    }

    private func issueText(_ issue: FormFillPreviewCore.Issue) -> String {
        switch issue {
        case .sensitive: String(localized: "Locked — sensitive field")
        case .disabled: String(localized: "Read-only")
        case .tooLong: String(localized: "Too long")
        case .fingerprintChanged, .pageChanged: String(localized: "Page changed")
        case .rolledBack: String(localized: "Reverted by the page")
        case .missing, .unsupported: String(localized: "Not supported")
        }
    }

    private func seedRows() {
        guard let draft else {
            rowStates = [:]
            return
        }
        var next: [String: RowState] = [:]
        for row in draft.rows {
            next[row.id] = RowState(enabled: row.enabled,
                                    value: row.suggestedValue,
                                    checked: row.suggestedChecked ?? row.field.checked)
        }
        rowStates = next
        status = nil
    }

    private func setEnabled(_ row: FormFillPreviewCore.Row, _ enabled: Bool) {
        var state = rowStates[row.id] ?? RowState(enabled: row.enabled,
                                                  value: row.suggestedValue,
                                                  checked: row.suggestedChecked ?? row.field.checked)
        state.enabled = enabled
        rowStates[row.id] = state
    }

    private func setValue(_ row: FormFillPreviewCore.Row, _ value: String) {
        var state = rowStates[row.id] ?? RowState(enabled: row.enabled,
                                                  value: row.suggestedValue,
                                                  checked: row.suggestedChecked ?? row.field.checked)
        state.value = value
        if !value.isEmpty { state.enabled = true }
        rowStates[row.id] = state
    }

    private func setChecked(_ row: FormFillPreviewCore.Row, _ checked: Bool) {
        var state = rowStates[row.id] ?? RowState(enabled: row.enabled,
                                                  value: row.suggestedValue,
                                                  checked: row.suggestedChecked ?? row.field.checked)
        state.checked = checked
        state.enabled = true
        rowStates[row.id] = state
    }

    private func apply() async {
        guard let draft else { return }
        let edits = draft.rows.map { row -> FormFillPreviewCore.Edit in
            let state = rowStates[row.id] ?? RowState(enabled: row.enabled,
                                                      value: row.suggestedValue,
                                                      checked: row.suggestedChecked ?? row.field.checked)
            return FormFillPreviewCore.Edit(id: row.id, enabled: state.enabled,
                                            value: state.value, checked: state.checked)
        }
        busy = true
        let outcome = await store.apply(edits: edits, expectFingerprint: draft.fingerprint)
        status = outcome.message
        busy = false
    }
}
