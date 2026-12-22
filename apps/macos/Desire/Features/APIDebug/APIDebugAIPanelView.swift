import AppKit
import SwiftUI

/// Contextual AI rail: generate a request from natural language/cURL or
/// explain the active request, response and stream transcript.
struct APIDebugAIPanelView: View {
    @ObservedObject var store: APIDebugStore
    @Environment(\.appAccent) private var appAccent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().opacity(0.5)
            contextPill
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    intro
                    if let error = store.aiError {
                        errorCard(error)
                    }
                    outputCard
                }
                .padding(.horizontal, 11)
                .padding(.top, 10)
                .padding(.bottom, 12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider().opacity(0.5)
            composer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(APIDebugDesign.surfaceBackground)
        .accessibilityIdentifier("apiDebug.aiPanel")
    }

    private var header: some View {
        HStack(spacing: 7) {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(appAccent.opacity(0.14))
                Image(systemName: "sparkles")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(appAccent)
            }
            .frame(width: 22, height: 22)
            Text(String(localized: "AI Assistant"))
                .font(.system(size: 11.5, weight: .semibold))
            if store.aiBusy {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.7)
            }
            Spacer(minLength: 4)
            if store.aiBusy {
                Button {
                    store.cancelAI()
                } label: {
                    Text(String(localized: "Stop"))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.red)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("apiDebug.ai.stop")
            }
        }
        .padding(.horizontal, 11)
        .frame(height: 40)
    }

    private var contextPill: some View {
        HStack(spacing: 6) {
            Text(String(localized: "Current"))
                .font(.system(size: 9.5))
                .foregroundStyle(.tertiary)
            APIDebugMethodBadge(method: store.request.method,
                                protocolKind: store.request.protocolKind,
                                width: 30)
            Text(verbatim: contextLabel)
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 4)
            HStack(spacing: 3) {
                Image(systemName: "lock")
                    .font(.system(size: 8, weight: .semibold))
                Text(String(localized: "Redacted"))
                    .font(.system(size: 8.5, weight: .semibold))
            }
            .foregroundStyle(.green)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.green.opacity(0.12)))
        }
        .padding(.horizontal, 11)
        .padding(.top, 9)
        .padding(.bottom, 2)
        .accessibilityIdentifier("apiDebug.ai.context")
    }

    private var contextLabel: String {
        let raw = store.request.url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return "—" }
        if let range = raw.range(of: "://") {
            let rest = raw[range.upperBound...]
            if let slash = rest.firstIndex(of: "/") {
                return String(rest[slash...])
            }
            return "/"
        }
        if let close = raw.range(of: "}}") {
            let rest = raw[close.upperBound...]
            return rest.isEmpty ? "/" : String(rest)
        }
        return raw
    }

    private var intro: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "sparkles")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .padding(.top, 1)
            Text(String(localized: "Describe the request or paste a cURL command; AI can fill the editor or explain the response."))
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func errorCard(_ error: String) -> some View {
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
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.orange.opacity(0.08))
        )
        .accessibilityIdentifier("apiDebug.ai.error")
    }

    private var outputCard: some View {
        VStack(alignment: .leading, spacing: 6) {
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
                            .frame(width: 20, height: 20)
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "Copy AI output"))
                    .accessibilityIdentifier("apiDebug.ai.copy")
                }
            }
            if store.aiOutput.isEmpty {
                Text(String(localized: "AI output will appear here."))
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 1)
            } else {
                Text(store.aiOutput)
                    .font(.system(size: 11.5))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("apiDebug.ai.output")
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(APIDebugDesign.panelBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(APIDebugDesign.border, lineWidth: 0.5)
        )
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 7) {
            ZStack(alignment: .topLeading) {
                if store.aiPrompt.isEmpty {
                    Text(String(localized: "e.g. POST JSON to /users with a bearer token, or paste a cURL command"))
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 8)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $store.aiPrompt)
                    .font(.system(size: 11.5))
                    .scrollContentBackground(.hidden)
                    .padding(4)
                    .frame(height: 76)
                    .accessibilityIdentifier("apiDebug.ai.prompt")
            }
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(APIDebugDesign.fieldBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(APIDebugDesign.border, lineWidth: 0.5)
            )

            HStack(spacing: 6) {
                Button {
                    store.generateWithAI()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "wand.and.stars")
                            .font(.system(size: 10, weight: .semibold))
                        Text(String(localized: "Generate Request"))
                            .font(.system(size: 10.5, weight: .semibold))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .tint(appAccent)
                .disabled(store.aiBusy)
                .accessibilityIdentifier("apiDebug.ai.generate")

                Button {
                    store.explainWithAI()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "text.magnifyingglass")
                            .font(.system(size: 10, weight: .medium))
                        Text(String(localized: "Explain Response"))
                            .font(.system(size: 10.5, weight: .medium))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(store.aiBusy)
                .accessibilityIdentifier("apiDebug.ai.explain")
            }
        }
        .padding(10)
    }
}
