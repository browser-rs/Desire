import SwiftUI

/// Environment editor: named variable scopes resolving `{{name}}` placeholders
/// in URLs, headers, bodies, and auth fields.
struct APIDebugEnvironmentSheet: View {
    @ObservedObject var store: APIDebugStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent: Color
    @State private var selectedID: UUID?

    init(store: APIDebugStore) {
        self.store = store
        _selectedID = State(initialValue: store.activeEnvironmentID ?? store.environments.first?.id)
    }

    private var selected: APIDebugEnvironment? {
        guard let selectedID else { return nil }
        return store.environments.first { $0.id == selectedID }
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "slider.horizontal.3",
            title: String(localized: "Environments"),
            width: 680,
            height: 460,
            showsFooter: false,
            scrollsContent: false,
            actions: {
                Button(String(localized: "Done")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                HStack(spacing: 0) {
                    environmentList
                        .frame(width: 176)
                    Divider()
                    environmentDetail
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5))
            },
            footer: { EmptyView() }
        )
    }

    private var environmentList: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(store.environments) { env in
                        Button {
                            selectedID = env.id
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: store.activeEnvironmentID == env.id
                                      ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 10))
                                    .foregroundStyle(store.activeEnvironmentID == env.id
                                                     ? appAccent : Color.secondary)
                                Text(verbatim: env.name.isEmpty ? "—" : env.name)
                                    .font(.system(size: 11.5, weight: selectedID == env.id ? .semibold : .regular))
                                    .foregroundStyle(selectedID == env.id ? AnyShapeStyle(appAccent) : AnyShapeStyle(.primary))
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 6)
                                .fill(selectedID == env.id ? appAccent.opacity(0.12) : Color.clear))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(8)
            }
            Divider()
            HStack(spacing: 8) {
                Button {
                    let id = store.addEnvironment()
                    selectedID = id
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.plain)
                .help(String(localized: "Add Environment"))
                .accessibilityIdentifier("apiDebug.env.add")
                Button {
                    guard let selectedID else { return }
                    store.deleteEnvironment(selectedID)
                    self.selectedID = store.environments.first?.id
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.plain)
                .disabled(selectedID == nil)
                .help(String(localized: "Delete Environment"))
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color(nsColor: .controlBackgroundColor))
        }
    }

    @ViewBuilder
    private var environmentDetail: some View {
        if let env = selected {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(String(localized: "Name"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .frame(width: 58, alignment: .trailing)
                    TextField(String(localized: "Environment name"),
                              text: Binding(
                                get: { store.environments.first(where: { $0.id == env.id })?.name ?? "" },
                                set: { store.renameEnvironment(env.id, name: $0) }))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                        .accessibilityIdentifier("apiDebug.env.name")
                    if store.activeEnvironmentID == env.id {
                        Label(String(localized: "Active"), systemImage: "checkmark.circle.fill")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(appAccent)
                    } else {
                        Button(String(localized: "Set Active")) {
                            store.setActiveEnvironment(env.id)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("apiDebug.env.activate")
                    }
                }
                HStack {
                    Text(String(localized: "Variables"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        store.addEnvironmentVariable(environmentID: env.id)
                    } label: {
                        Label(String(localized: "Add Variable"), systemImage: "plus")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(appAccent)
                    .accessibilityIdentifier("apiDebug.env.var.add")
                }
                if env.variables.isEmpty {
                    Text(String(localized: "No variables yet. Add a variable such as baseUrl or apiToken."))
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            ForEach(env.variables) { variable in
                                HStack(spacing: 6) {
                                    Toggle("", isOn: Binding(
                                        get: { lookupVariable(env.id, variable.id)?.enabled ?? true },
                                        set: { store.setEnvironmentVariable(environmentID: env.id, variableID: variable.id, enabled: $0) }))
                                        .toggleStyle(.checkbox)
                                        .labelsHidden()
                                    TextField(String(localized: "Variable"), text: Binding(
                                        get: { lookupVariable(env.id, variable.id)?.name ?? "" },
                                        set: { store.setEnvironmentVariable(environmentID: env.id, variableID: variable.id, name: $0) }))
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 11, design: .monospaced))
                                        .frame(width: 150)
                                    TextField(String(localized: "Value"), text: Binding(
                                        get: { lookupVariable(env.id, variable.id)?.value ?? "" },
                                        set: { store.setEnvironmentVariable(environmentID: env.id, variableID: variable.id, value: $0) }))
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 11, design: .monospaced))
                                    Button {
                                        store.removeEnvironmentVariable(environmentID: env.id, variableID: variable.id)
                                    } label: {
                                        Image(systemName: "minus.circle")
                                            .font(.system(size: 11))
                                            .foregroundStyle(.tertiary)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
                Spacer(minLength: 0)
                Text(String(localized: "Use {{name}} in the URL, headers, body, or auth fields."))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }
            .padding(14)
        } else {
            VStack(spacing: 8) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 22, weight: .light))
                    .foregroundStyle(.tertiary)
                Text(String(localized: "Create an environment to reuse variables across requests."))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button(String(localized: "Add Environment")) {
                    let id = store.addEnvironment()
                    selectedID = id
                }
                .buttonStyle(.borderedProminent)
                .tint(appAccent)
                .controlSize(.small)
            }
            .padding(24)
        }
    }

    private func lookupVariable(_ envID: UUID, _ variableID: UUID) -> APIDebugKeyValue? {
        store.environments.first { $0.id == envID }?
            .variables.first { $0.id == variableID }
    }
}
