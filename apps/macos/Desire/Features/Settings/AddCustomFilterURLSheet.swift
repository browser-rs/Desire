import SwiftUI

/// 从 URL 添加自定义过滤列表（v0.9.29 ①-1）。
struct AddCustomFilterURLSheet: View {
    @ObservedObject private var store = FilterListStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var urlText = ""
    @State private var errorText: String?
    @State private var adding = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "list.bullet.rectangle")
                    .foregroundStyle(.secondary)
                Text(String(localized: "Add Custom Filter List"))
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(String(localized: "Name (optional)"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField(String(localized: "Company Rules"), text: $name)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("filters.add.name")
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(String(localized: "Filter list URL"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField("https://example.com/rules.txt", text: $urlText)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("filters.add.url")
            }
            if let errorText {
                Text(errorText)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button(String(localized: "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(adding ? String(localized: "Adding…") : String(localized: "Add")) { add() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(adding || urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("filters.add.confirm")
            }
        }
        .padding(18)
        .frame(width: 420)
    }

    private func add() {
        let rawURL: String
        switch FilterListCore.validateURL(urlText) {
        case .failure(let failure):
            errorText = failure.message
            return
        case .success(let url):
            rawURL = url.absoluteString
        }
        adding = true
        errorText = nil
        Task { @MainActor in
            defer { adding = false }
            guard let url = URL(string: rawURL) else {
                errorText = FilterListCore.Failure.invalidURL.message
                return
            }
            let result = await store.addCustomList(
                name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : name,
                url: url)
            if result.created {
                dismiss()
            } else {
                errorText = result.error ?? String(localized: "Could not add filter list")
            }
        }
    }
}
