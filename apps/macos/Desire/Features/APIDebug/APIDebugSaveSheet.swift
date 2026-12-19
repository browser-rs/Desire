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
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                Image(systemName: "square.and.arrow.down")
                    .foregroundStyle(appAccent)
                Text(String(localized: "Save Request"))
                    .font(.system(size: 13, weight: .semibold))
            }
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
            HStack {
                Spacer()
                Button(String(localized: "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(String(localized: "Save")) { save() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .tint(appAccent)
                    .accessibilityIdentifier("apiDebug.save.confirm")
            }
        }
        .padding(16)
        .frame(width: 360)
    }

    private func save() {
        store.saveCurrent(name: name)
        dismiss()
    }
}
