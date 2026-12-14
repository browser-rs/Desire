import AppKit
import SwiftUI

/// 设置 ▸ Agent ▸ 划词动作（v0.9.23 ③-1）：启停、上下移动、编辑标题/图标/提示词、
/// 新增自定义动作（提示词用 `{selection}` 占位符）。默认 8 条可禁用不可删。
struct SelectionActionsSettingsSection: View {
    @ObservedObject private var store = SelectionActionStore.shared
    @State private var editing: SelectionActionCore.Action?
    @State private var draftTitle = ""
    @State private var draftSymbol = ""
    @State private var draftPrompt = ""
    @State private var newTitle = ""
    @State private var newSymbol = "text.bubble"
    @State private var newPrompt = ""
    @State private var errorText: String?

    var body: some View {
        SettingsContainer {
            SettingsSection(
                title: String(localized: "Selection Actions"),
                subtitle: String(localized: "Actions shown next to selected text. Prompts use {selection} for the selected text; actions beyond five fold into More."),
                icon: "text.cursor"
            ) {
                ForEach(Array(store.actions.enumerated()), id: \.element.id) { index, action in
                    SettingsRow(action.title, systemImage: action.symbol) {
                        HStack(spacing: 8) {
                            Button {
                                errorText = store.move(id: action.id, toIndex: index - 1)
                            } label: {
                                Image(systemName: "chevron.up")
                            }
                            .buttonStyle(.plain)
                            .disabled(index == 0)
                            .accessibilityLabel(Text(String(localized: "Move action up")))

                            Button {
                                errorText = store.move(id: action.id, toIndex: index + 1)
                            } label: {
                                Image(systemName: "chevron.down")
                            }
                            .buttonStyle(.plain)
                            .disabled(index >= store.actions.count - 1)
                            .accessibilityLabel(Text(String(localized: "Move action down")))

                            Button(String(localized: "Edit")) { beginEdit(action) }
                                .buttonStyle(.plain)
                                .font(.system(size: 11))

                            if !action.isBuiltin {
                                Button {
                                    errorText = store.remove(id: action.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .foregroundStyle(.red.opacity(0.85))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(Text(String(localized: "Delete action")))
                            }

                            Toggle("", isOn: Binding(
                                get: { action.enabled },
                                set: { newValue in
                                    errorText = store.setEnabled(newValue, id: action.id)
                                }))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .accessibilityLabel(Text(action.title))
                        }
                    }
                    SettingsRowDivider()
                }
                HStack(spacing: 8) {
                    TextField(String(localized: "Title"), text: $newTitle)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 130)
                    TextField(String(localized: "SF Symbol"), text: $newSymbol)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 110)
                    TextField(String(localized: "Prompt (use {selection})"), text: $newPrompt)
                        .textFieldStyle(.roundedBorder)
                    Button(String(localized: "Add")) {
                        if let failure = store.addCustom(title: newTitle, symbol: newSymbol,
                                                         prompt: newPrompt) {
                            errorText = failure
                        } else {
                            newTitle = ""
                            newSymbol = "text.bubble"
                            newPrompt = ""
                            errorText = nil
                        }
                    }
                    .buttonStyle(.bordered)
                }
                if let errorText {
                    Text(errorText)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                }
                HStack {
                    Spacer()
                    Button(String(localized: "Reset to Defaults")) {
                        store.resetDefaults()
                        errorText = nil
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                }
            }
        }
        .sheet(item: $editing) { action in
            editSheet(action)
        }
    }

    private func beginEdit(_ action: SelectionActionCore.Action) {
        draftTitle = action.title
        draftSymbol = action.symbol
        draftPrompt = action.prompt
        editing = action
    }

    private func editSheet(_ action: SelectionActionCore.Action) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(String(localized: "Edit Selection Action"))
                .font(.system(size: 13, weight: .semibold))
            TextField(String(localized: "Title"), text: $draftTitle)
                .textFieldStyle(.roundedBorder)
            TextField(String(localized: "SF Symbol"), text: $draftSymbol)
                .textFieldStyle(.roundedBorder)
            TextEditor(text: $draftPrompt)
                .font(.system(size: 12))
                .frame(height: 110)
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(Color(nsColor: .separatorColor), lineWidth: 0.5)
                )
            Text(String(localized: "Use {selection} where the selected text should go."))
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button(String(localized: "Cancel")) { editing = nil }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                Button(String(localized: "Save")) {
                    var updated = action
                    updated.title = draftTitle
                    updated.symbol = draftSymbol
                    updated.prompt = draftPrompt
                    if let failure = store.update(updated) {
                        errorText = failure
                    } else {
                        errorText = nil
                        editing = nil
                    }
                }
                .buttonStyle(.borderedProminent)
            }
            .font(.system(size: 12))
        }
        .padding(14)
        .frame(width: 430)
    }
}
