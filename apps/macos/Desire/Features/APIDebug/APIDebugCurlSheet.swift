import SwiftUI

/// Import a cURL command into the request editor.
struct APIDebugCurlSheet: View {
    @ObservedObject var store: APIDebugStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent: Color
    @State private var text = ""
    @State private var errorText: String?

    var body: some View {
        DesireSheetScaffold(
            icon: "terminal",
            title: String(localized: "Import cURL"),
            subtitle: String(localized: "Paste a cURL command. Method, URL, headers, body, and basic auth are imported."),
            width: 560,
            height: 400,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 8) {
                    TextEditor(text: $text)
                        .font(.system(size: 11.5, design: .monospaced))
                        .scrollContentBackground(.hidden)
                        .padding(6)
                        .frame(height: 180)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color(nsColor: .textBackgroundColor).opacity(0.85)))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 0.5))
                        .accessibilityIdentifier("apiDebug.curl.text")
                    if let errorText {
                        DesireSheetNotice(kind: .warning, message: errorText)
                            .accessibilityIdentifier("apiDebug.curl.error")
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Cancel")) { dismiss() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .keyboardShortcut(.cancelAction)
                    Button(String(localized: "Import")) { importCurl() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .keyboardShortcut(.defaultAction)
                        .tint(appAccent)
                        .accessibilityIdentifier("apiDebug.curl.import")
                }
            }
        )
    }

    private func importCurl() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorText = String(localized: "Paste a cURL command first.")
            return
        }
        if store.importCurl(trimmed) {
            dismiss()
        } else {
            errorText = store.errorMessage ?? String(localized: "The cURL command could not be parsed.")
        }
    }
}
