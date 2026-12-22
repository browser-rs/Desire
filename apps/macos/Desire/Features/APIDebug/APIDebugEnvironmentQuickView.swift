import SwiftUI

/// Popover with environment switching and quick local variable editing.
struct APIDebugEnvironmentQuickView: View {
    @ObservedObject var store: APIDebugStore
    let onManage: () -> Void

    @Environment(\.appAccent) private var appAccent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(String(localized: "Environments"))
                    .font(.system(size: 11.5, weight: .semibold))
                Spacer()
                Button {
                    onManage()
                } label: {
                    Text(String(localized: "Manage Environments"))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(appAccent)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            Divider().opacity(0.5)

            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(store.environments) { env in
                        environmentRow(env)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 6)
            }
            .frame(maxHeight: 150)

            Divider().opacity(0.5)

            if let env = store.activeEnvironment {
                HStack(spacing: 6) {
                    Text(String(format: String(localized: "%@ Variables"), env.name))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Button {
                        store.addEnvironmentVariable(environmentID: env.id)
                    } label: {
                        Label(String(localized: "Add Variable"), systemImage: "plus")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(appAccent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("apiDebug.env.quick.add")
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .padding(.bottom, 5)

                if env.variables.isEmpty {
                    Text(String(localized: "No variables yet."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                } else {
                    ScrollView {
                        VStack(spacing: 5) {
                            ForEach(env.variables) { variable in
                                variableRow(envID: env.id, variable: variable)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 6)
                    }
                    .frame(maxHeight: 180)
                }

                Text(String(localized: "Use {{name}} in the URL, headers, body, or auth fields."))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(String(localized: "No variables yet."))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                    .padding(12)
            }
        }
        .frame(width: 344)
        .background(APIDebugDesign.panelBackground)
    }

    private func environmentRow(_ env: APIDebugEnvironment) -> some View {
        let active = store.activeEnvironmentID == env.id
        return Button {
            store.setActiveEnvironment(env.id)
        } label: {
            HStack(spacing: 7) {
                Image(systemName: active ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 11))
                    .foregroundStyle(active ? appAccent : Color.secondary.opacity(0.6))
                Text(verbatim: env.name.isEmpty ? "—" : env.name)
                    .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if active {
                    Text(String(localized: "Active"))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.green)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.green.opacity(0.12)))
                } else {
                    Text(String(format: String(localized: "%lld variables"), env.variables.count))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 6)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(active ? appAccent.opacity(0.12) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("apiDebug.env.option.\(env.id.uuidString)")
    }

    private func variableRow(envID: UUID, variable: APIDebugKeyValue) -> some View {
        HStack(spacing: 6) {
            Text(verbatim: variable.name.isEmpty ? "—" : variable.name)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 92, alignment: .leading)
            TextField("", text: valueBinding(envID: envID, variableID: variable.id))
                .textFieldStyle(.plain)
                .font(.system(size: 10.5, design: .monospaced))
                .padding(.horizontal, 7)
                .frame(height: 25)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(APIDebugDesign.fieldBackground)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(APIDebugDesign.border, lineWidth: 0.5)
                )
                .accessibilityIdentifier("apiDebug.env.quick.value.\(variable.id.uuidString)")
        }
        .contextMenu {
            Button(role: .destructive) {
                store.removeEnvironmentVariable(environmentID: envID, variableID: variable.id)
            } label: {
                Label(String(localized: "Delete"), systemImage: "trash")
            }
        }
    }

    private func valueBinding(envID: UUID, variableID: UUID) -> Binding<String> {
        Binding(
            get: {
                store.environments.first(where: { $0.id == envID })?
                    .variables.first(where: { $0.id == variableID })?.value ?? ""
            },
            set: { newValue in
                store.setEnvironmentVariable(environmentID: envID, variableID: variableID,
                                             value: newValue)
            })
    }
}
