import SwiftUI

/// Save-current-request dialog for collections.
struct APIDebugSaveSheet: View {
    @ObservedObject var store: APIDebugStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent: Color
    @State private var name: String

    init(store: APIDebugStore) {
        self.store = store
        _name = State(initialValue: store.request.name)
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "square.and.arrow.down",
            title: String(localized: "Save Request"),
            width: 360,
            height: 210,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 8) {
                    TextField(String(localized: "Untitled Request"), text: $name)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                        .onSubmit { save() }
                        .accessibilityIdentifier("apiDebug.save.name")
                    Text(store.selectedSavedID == nil
                         ? String(localized: "Saved locally in Collections.")
                         : String(localized: "Updates the selected saved request."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Cancel")) { dismiss() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .keyboardShortcut(.cancelAction)
                    Button(String(localized: "Save")) { save() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .keyboardShortcut(.defaultAction)
                        .tint(appAccent)
                        .accessibilityIdentifier("apiDebug.save.confirm")
                }
            }
        )
    }

    private func save() {
        store.saveCurrent(name: name)
        dismiss()
    }
}
