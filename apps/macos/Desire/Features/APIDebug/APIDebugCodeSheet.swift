import AppKit
import SwiftUI

/// Generated code snippets for the active request and environment.
struct APIDebugCodeSheet: View {
    @ObservedObject var store: APIDebugStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent: Color
    @State private var language: APIDebugCodeLanguage = .curl
    @State private var copied = false

    private var snippet: String {
        APIDebugInspectCore.codeSnippet(language, request: store.request,
                                        environment: store.activeEnvironment)
    }

    private var requestSummary: String {
        let method = store.request.protocolKind == .websocket
            ? "WS"
            : store.request.method.rawValue.uppercased()
        let url = store.request.url.trimmingCharacters(in: .whitespacesAndNewlines)
        return url.isEmpty ? method : "\(method) \(url)"
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "chevron.left.forwardslash.chevron.right",
            title: String(localized: "Code Snippet"),
            subtitle: requestSummary,
            width: 760,
            height: 560,
            scrollsContent: false,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Picker("", selection: $language) {
                            Text(verbatim: "cURL").tag(APIDebugCodeLanguage.curl)
                            Text(verbatim: "JavaScript").tag(APIDebugCodeLanguage.fetch)
                            Text(verbatim: "Swift").tag(APIDebugCodeLanguage.swift)
                            Text(verbatim: "Python").tag(APIDebugCodeLanguage.python)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 360)
                        .onChange(of: language) { _, _ in copied = false }
                        Spacer()
                        Text(String(localized: "Generated locally from the current request."))
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                    ScrollView([.vertical, .horizontal]) {
                        Text(verbatim: snippet)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: true, vertical: false)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(APIDebugDesign.codeBackground)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(APIDebugDesign.border, lineWidth: 0.5)
                    )
                    .accessibilityIdentifier("apiDebug.code.snippet")
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Text(String(localized: "Environment variables are resolved using the active environment."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(snippet, forType: .string)
                        copied = true
                    } label: {
                        Label(copied ? String(localized: "Copied") : String(localized: "Copy"),
                              systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("apiDebug.code.copy")
                    Button(String(localized: "Done")) { dismiss() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .tint(appAccent)
                        .keyboardShortcut(.defaultAction)
                }
            }
        )
    }
}
