import SwiftUI

/// Save-current-request dialog for collections, including optional folder grouping.
struct APIDebugSaveSheet: View {
    @ObservedObject var store: APIDebugStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent: Color
    @State private var name: String
    @State private var folder: String

    init(store: APIDebugStore) {
        self.store = store
        _name = State(initialValue: store.request.name)
        let existingFolder = store.selectedSavedID.flatMap { id in
            store.savedRequests.first(where: { $0.id == id })?.folder
        }
        _folder = State(initialValue: existingFolder ?? "")
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "square.and.arrow.down",
            title: String(localized: "Save Request"),
            width: 400,
            height: 262,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(String(localized: "Name"))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        TextField(String(localized: "Untitled Request"), text: $name)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12))
                            .onSubmit { save() }
                            .accessibilityIdentifier("apiDebug.save.name")
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(String(localized: "Folder"))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        TextField(String(localized: "Folder (optional)"), text: $folder)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12))
                            .onSubmit { save() }
                            .accessibilityIdentifier("apiDebug.save.folder")
                    }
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
        store.saveCurrent(name: name, folder: folder, replaceFolder: true)
        dismiss()
    }
}
