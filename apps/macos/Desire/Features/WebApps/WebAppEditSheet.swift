import SwiftUI

/// Edit an installed Web App's name and start URL.
struct WebAppEditSheet: View {
    let app: WebApp
    @ObservedObject private var store = WebAppStore.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent: Color
    @State private var name: String
    @State private var urlText: String
    @State private var errorMessage: String?

    init(app: WebApp) {
        self.app = app
        _name = State(initialValue: app.name)
        _urlText = State(initialValue: app.startURL)
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "pencil",
            title: String(localized: "Edit Web App"),
            subtitle: app.host,
            width: 480,
            height: 310,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(String(localized: "Name"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        TextField(String(localized: "Name"), text: $name)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12.5))
                            .accessibilityIdentifier("webapp.edit.name")
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(String(localized: "Start URL"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        TextField("https://example.com/", text: $urlText)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                            .onSubmit { save() }
                            .accessibilityIdentifier("webapp.edit.url")
                    }
                    Text(String(localized: "Changing the origin clears the cached manifest icon and restores the new site's favicon."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let errorMessage {
                        DesireSheetNotice(kind: .warning, message: errorMessage)
                            .accessibilityIdentifier("webapp.edit.error")
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    Button(String(localized: "Cancel")) { dismiss() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .keyboardShortcut(.cancelAction)
                    Button(String(localized: "Save")) { save() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .tint(appAccent)
                        .keyboardShortcut(.defaultAction)
                        .disabled(!canSave)
                        .accessibilityIdentifier("webapp.edit.save")
                }
            }
        )
        .accessibilityIdentifier("webapp.edit.sheet")
    }

    private func save() {
        switch store.editApp(id: app.id, name: name, startURL: urlText) {
        case .success:
            dismiss()
        case .failure(let failure):
            errorMessage = failure.message
        }
    }
}
