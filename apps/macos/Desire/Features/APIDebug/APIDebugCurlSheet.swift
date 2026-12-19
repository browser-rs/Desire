import SwiftUI

/// Import a cURL command into the request editor.
struct APIDebugCurlSheet: View {
    @ObservedObject var store: APIDebugStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent: Color
    @State private var text = ""
    @State private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "terminal")
                    .foregroundStyle(appAccent)
                Text(String(localized: "Import cURL"))
                    .font(.system(size: 13, weight: .semibold))
            }
            Text(String(localized: "Paste a cURL command. Method, URL, headers, body, and basic auth are imported."))
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            TextEditor(text: $text)
                .font(.system(size: 11.5, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(6)
                .frame(height: 180)
                .background(RoundedRectangle(cornerRadius: 7)
                    .fill(Color(nsColor: .textBackgroundColor).opacity(0.85)))
                .overlay(RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 0.5))
                .accessibilityIdentifier("apiDebug.curl.text")
            if let errorText {
                Text(verbatim: errorText)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("apiDebug.curl.error")
            }
            HStack {
                Spacer()
                Button(String(localized: "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(String(localized: "Import")) { importCurl() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .tint(appAccent)
                    .accessibilityIdentifier("apiDebug.curl.import")
            }
        }
        .padding(16)
        .frame(width: 560)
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
