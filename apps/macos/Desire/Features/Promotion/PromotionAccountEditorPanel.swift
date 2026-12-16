import Foundation
import SwiftUI

struct PromotionAccountEditorPanel: View {
    let original: PromotionAccount?
    @Environment(\.dismiss) private var dismiss
    @State private var domain: OperationDomain
    @State private var platform: String
    @State private var handle: String
    @State private var url: String
    @State private var note: String
    @State private var error: String?

    init(account: PromotionAccount? = nil) {
        original = account
        _domain = State(initialValue: account?.domain ?? .media)
        _platform = State(initialValue: account?.platform ?? "Discourse")
        _handle = State(initialValue: account?.handle ?? "")
        _url = State(initialValue: account?.url ?? "")
        _note = State(initialValue: account?.note ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(original == nil ? String(localized: "New Account") : String(localized: "Edit Operations Account")).font(.headline)
            Form {
                Picker("Account domain", selection: $domain) {
                    ForEach(OperationDomain.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                HStack {
                    TextField("Platform", text: $platform).accessibilityIdentifier("ops.account.platform")
                    Menu("Platform presets") {
                        ForEach(["掘金", "知乎", "V2EX", "Discourse"], id: \.self) { value in
                            Button(value) { platform = value }
                        }
                    }.fixedSize()
                }
                TextField("Handle", text: $handle).accessibilityIdentifier("ops.account.handle")
                TextField("Profile URL", text: $url).accessibilityIdentifier("ops.account.url")
                TextField("Note", text: $note, axis: .vertical).lineLimit(3...5)
                    .accessibilityIdentifier("ops.account.note")
            }
            if original != nil {
                Text("Changing the platform, handle or domain removes the session binding. Browser cookies and metric history are retained.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let error { Text(error).foregroundStyle(.red).font(.caption) }
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save") {
                    if let code = PromotionAccountManagementStore.shared.save(id: original?.id,
                        expectedRevision: original?.effectiveUpdatedAt, domain: domain, platform: platform,
                        handle: handle, url: url, note: note) {
                        error = PromotionAccountManagementStore.message(code)
                    } else { dismiss() }
                }.keyboardShortcut(.defaultAction).accessibilityIdentifier("ops.account.save")
            }
        }.padding(20).frame(width: 560).accessibilityIdentifier("ops.account.editor")
    }
}
