import AppKit
import SwiftUI

/// AI assistant rail: generate a request from natural language/cURL, or explain
/// the current request/response. Uses the app's active AI provider profile.
struct APIDebugAIPanelView: View {
    @ObservedObject var store: APIDebugStore
    @Environment(\.appAccent) private var appAccent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(appAccent)
                Text(String(localized: "AI Assistant"))
                    .font(.system(size: 12.5, weight: .semibold))
                if store.aiBusy {
                    ProgressView().controlSize(.mini)
                }
                Spacer(minLength: 0)
                if store.aiBusy {
                    Button(String(localized: "Stop")) {
                        store.cancelAI()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("apiDebug.ai.stop")
                }
            }
            Text(String(localized: "Describe the request or paste a cURL command; AI can fill the editor or explain the response."))
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ZStack(alignment: .topLeading) {
                TextEditor(text: $store.aiPrompt)
                    .font(.system(size: 11.5))
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .frame(height: 106)
                    .background(RoundedRectangle(cornerRadius: 7)
                        .fill(Color(nsColor: .textBackgroundColor).opacity(0.85)))
                    .overlay(RoundedRectangle(cornerRadius: 7)
                        .strokeBorder(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 0.5))
                    .accessibilityIdentifier("apiDebug.ai.prompt")
                if store.aiPrompt.isEmpty {
                    Text(String(localized: "e.g. POST JSON to /users with a bearer token, or paste a cURL command"))
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 10)
                        .allowsHitTesting(false)
                }
            }
            HStack(spacing: 6) {
                Button {
                    store.generateWithAI()
                } label: {
                    Label(String(localized: "Generate Request"), systemImage: "wand.and.stars")
                        .font(.system(size: 11, weight: .medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(appAccent)
                .controlSize(.small)
                .disabled(store.aiBusy)
                .accessibilityIdentifier("apiDebug.ai.generate")

                Button {
                    store.explainWithAI()
                } label: {
                    Label(String(localized: "Explain Response"), systemImage: "text.magnifyingglass")
                        .font(.system(size: 11, weight: .medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(store.aiBusy)
                .accessibilityIdentifier("apiDebug.ai.explain")
            }
            if let error = store.aiError {
                HStack(alignment: .top, spacing: 5) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                    Text(verbatim: error)
                        .font(.system(size: 10.5))
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                .foregroundStyle(.orange)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.orange.opacity(0.08)))
                .accessibilityIdentifier("apiDebug.ai.error")
            }
            Divider()
            HStack {
                Text(String(localized: "Output"))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !store.aiOutput.isEmpty {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(store.aiOutput, forType: .string)
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "Copy AI output"))
                    .accessibilityIdentifier("apiDebug.ai.copy")
                }
            }
            ScrollView {
                if store.aiOutput.isEmpty {
                    Text(String(localized: "AI output will appear here."))
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 2)
                } else {
                    Text(store.aiOutput)
                        .font(.system(size: 11.5))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("apiDebug.ai.output")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.75))
        .accessibilityIdentifier("apiDebug.aiPanel")
    }
}
