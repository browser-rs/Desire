import SwiftUI

/// 从 URL 添加自定义过滤列表（v0.9.29 ①-1）。
struct AddCustomFilterURLSheet: View {
    @ObservedObject private var store = FilterListStore.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent: Color
    @State private var name = ""
    @State private var urlText = ""
    @State private var errorText: String?
    @State private var adding = false

    var body: some View {
        DesireSheetScaffold(
            icon: "list.bullet.rectangle",
            title: String(localized: "Add Custom Filter List"),
            accent: appAccent,
            width: 460,
            height: 302,
            actions: {},
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    DesireSectionCard {
                        VStack(alignment: .leading, spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(String(localized: "Name (optional)"))
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                                TextField("", text: $name,
                                          prompt: Text(String(localized: "Company Rules")))
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 12.5))
                                    .accessibilityIdentifier("filters.add.name")
                            }
                            Divider().opacity(0.5)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(String(localized: "Filter list URL"))
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                                TextField("", text: $urlText,
                                          prompt: Text(verbatim: "https://example.com/rules.txt"))
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 12.5))
                                    .accessibilityIdentifier("filters.add.url")
                            }
                        }
                    }
                    if let errorText {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.red)
                                .padding(.top, 1)
                            Text(errorText)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.red)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.red.opacity(0.08)))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.red.opacity(0.18), lineWidth: 0.5))
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    Button(String(localized: "Cancel")) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Button(adding ? String(localized: "Adding…") : String(localized: "Add")) { add() }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                        .tint(appAccent)
                        .disabled(adding || urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("filters.add.confirm")
                }
            })
        .accessibilityIdentifier("filters.add.sheet")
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
