import AppKit
import SwiftUI

/// Response pane: HTTP status/headers/pretty body, plus SSE event log and
/// WebSocket send/receive transcript.
struct APIDebugResponseView: View {
    @ObservedObject var store: APIDebugStore
    @Environment(\.appAccent) private var appAccent: Color
    @State private var tab: ResponseTab = .body
    @State private var pretty = true
    @State private var wsMessage = ""

    private enum ResponseTab: String, CaseIterable, Identifiable {
        case body, headers
        var id: String { rawValue }
        var title: String {
            switch self {
            case .body: return String(localized: "Body")
            case .headers: return String(localized: "Headers")
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            switch store.request.protocolKind {
            case .http:
                httpView
            case .sse:
                streamView(title: String(localized: "Event Stream"), isWebSocket: false)
            case .websocket:
                streamView(title: String(localized: "WebSocket"), isWebSocket: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.35))
        .accessibilityIdentifier("apiDebug.response")
    }

    // MARK: - HTTP

    private var httpView: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(String(localized: "Response"))
                    .font(.system(size: 12, weight: .semibold))
                if store.isSending {
                    ProgressView().controlSize(.mini)
                    Text(String(localized: "Sending…"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                if let response = store.response {
                    statusBadge(response)
                    Text(verbatim: "\(Int(response.durationMs.rounded())) ms")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Text(verbatim: ByteCountFormatter.string(fromByteCount: Int64(response.sizeBytes), countStyle: .file))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if let response = store.response {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(displayBody(response), forType: .string)
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "Copy response body"))
                    .accessibilityIdentifier("apiDebug.response.copy")
                }
                Picker("", selection: $tab) {
                    ForEach(ResponseTab.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 150)
                if tab == .body, store.response != nil {
                    Button {
                        pretty.toggle()
                    } label: {
                        Text(pretty ? String(localized: "Raw") : String(localized: "Pretty"))
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(appAccent)
                    .help(String(localized: "Toggle JSON formatting"))
                    .accessibilityIdentifier("apiDebug.response.pretty")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            if let error = store.errorMessage {
                errorBanner(error)
            }
            Divider()
            httpBody
        }
    }

    @ViewBuilder
    private var httpBody: some View {
        if store.isSending, store.response == nil {
            centeredHint(icon: "arrow.up.arrow.down.circle",
                         text: String(localized: "Sending request…"))
        } else if store.response == nil {
            centeredHint(icon: "arrow.up.arrow.down.circle",
                         text: store.errorMessage == nil
                            ? String(localized: "Send a request to see the response.")
                            : String(localized: "The request did not return a response."))
        } else if let response = store.response {
            if tab == .headers {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(response.headers.enumerated()), id: \.offset) { _, header in
                            HStack(alignment: .top, spacing: 10) {
                                Text(verbatim: header.name)
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 190, alignment: .leading)
                                Text(verbatim: header.value)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .padding(12)
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    APIDebugBodyTextView(text: displayBody(response))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if response.truncated {
                        Text(String(localized: "Response truncated to 2 MB."))
                            .font(.system(size: 10)).foregroundStyle(.orange).padding(.horizontal, 12)
                    }
                    if response.isBinary {
                        Text(String(localized: "Binary response shown as Base64."))
                            .font(.system(size: 10)).foregroundStyle(.secondary).padding(.horizontal, 12)
                    }
                }

            }
        }
    }

    private func displayBody(_ response: APIDebugResponse) -> String {
        guard pretty, !response.isBinary, tab == .body else { return response.bodyText }
        return store.formattedResponseBody ?? response.bodyText
    }

    private func statusBadge(_ response: APIDebugResponse) -> some View {
        HStack(spacing: 4) {
            Text(verbatim: "\(response.statusCode)")
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
            Text(verbatim: response.statusText)
                .font(.system(size: 10))
                .lineLimit(1)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(Capsule().fill(statusColor(response.statusCode).opacity(0.16)))
        .foregroundStyle(statusColor(response.statusCode))
    }

    private func statusColor(_ code: Int) -> Color {
        if (200..<300).contains(code) { return .green }
        if (300..<400).contains(code) { return .blue }
        if (400..<500).contains(code) { return .orange }
        return .red
    }

    // MARK: - SSE / WebSocket

    private func streamView(title: String, isWebSocket: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: isWebSocket ? "bolt.horizontal.circle" : "dot.radiowaves.left.and.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(appAccent)
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                streamStatusBadge
                if !isWebSocket, let response = store.response {
                    statusBadge(response)
                }
                Spacer(minLength: 8)
                if !store.streamItems.isEmpty {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(transcript, forType: .string)
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "Copy transcript"))
                    .accessibilityIdentifier("apiDebug.stream.copy")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            if let error = store.errorMessage {
                errorBanner(error)
            }
            Divider()
            streamList(isWebSocket: isWebSocket)
            if isWebSocket {
                Divider()
                webSocketComposer
            }
        }
    }

    private var streamStatusBadge: some View {
        let connected = store.streamConnected
        let color: Color = connected ? .green : (store.isStreaming ? .orange : .secondary)
        let label: String = connected
            ? String(localized: "Connected")
            : (store.isStreaming ? String(localized: "Connecting…") : String(localized: "Disconnected"))
        return HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(color)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(Capsule().fill(color.opacity(0.12)))
    }

    @ViewBuilder
    private func streamList(isWebSocket: Bool) -> some View {
        if store.streamItems.isEmpty {
            centeredHint(
                icon: isWebSocket ? "bolt.horizontal.circle" : "dot.radiowaves.left.and.right",
                text: isWebSocket
                    ? String(localized: "Connect to a WebSocket server, then send and receive messages here.")
                    : String(localized: "Connect to an SSE endpoint to see events as they stream in."))
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(store.streamItems) { item in
                        HStack(alignment: .top, spacing: 7) {
                            Text(verbatim: item.timestamp.formatted(date: .omitted, time: .standard))
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(.tertiary)
                                .frame(width: 76, alignment: .leading)
                            Text(streamKindTitle(item.kind))
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundStyle(streamKindColor(item.kind))
                                .frame(width: 54, alignment: .leading)
                            Text(verbatim: item.text)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(streamKindColor(item.kind))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 2)
                    }
                }
                .padding(.vertical, 8)
            }
            .accessibilityIdentifier("apiDebug.stream.list")
        }
    }

    private var webSocketComposer: some View {
        HStack(spacing: 8) {
            TextField(String(localized: "Message to send"), text: $wsMessage)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11.5, design: .monospaced))
                .onSubmit { sendWebSocket() }
                .accessibilityIdentifier("apiDebug.ws.input")
            Button {
                sendWebSocket()
            } label: {
                Label(String(localized: "Send Message"), systemImage: "paperplane")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.borderedProminent)
            .tint(appAccent)
            .disabled(!store.streamConnected || wsMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityIdentifier("apiDebug.ws.send")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func sendWebSocket() {
        guard store.streamConnected else { return }
        let text = wsMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        store.sendWebSocketMessage(text)
        wsMessage = ""
    }

    private var transcript: String {
        store.streamItems.map { item in
            "[\(item.kind.rawValue)] \(item.text)"
        }.joined(separator: "\n")
    }

    private func streamKindTitle(_ kind: APIDebugStreamKind) -> String {
        switch kind {
        case .info: return String(localized: "Info")
        case .sent: return String(localized: "Sent")
        case .received: return String(localized: "Received")
        case .error: return String(localized: "Error")
        case .closed: return String(localized: "Closed")
        }
    }

    private func streamKindColor(_ kind: APIDebugStreamKind) -> Color {
        switch kind {
        case .info: return .secondary
        case .sent: return .blue
        case .received: return .primary
        case .error: return .red
        case .closed: return .secondary
        }
    }

    // MARK: - Shared

    private func errorBanner(_ error: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10))
            Text(verbatim: error)
                .font(.system(size: 10.5))
                .lineLimit(2)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.orange)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.orange.opacity(0.08))
        .accessibilityIdentifier("apiDebug.error")
    }

    private func centeredHint(icon: String, text: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(.tertiary)
            Text(text)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(20)
    }
}


/// Native text layout keeps large payloads out of SwiftUI's Text layout path.
private struct APIDebugBodyTextView: NSViewRepresentable {
    let text: String

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let view = NSTextView(frame: .zero)
        view.isEditable = false
        view.isSelectable = true
        view.isRichText = false
        view.usesFindBar = true
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        view.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        view.textContainerInset = NSSize(width: 12, height: 12)
        view.font = .monospacedSystemFont(ofSize: 11.5, weight: .regular)
        view.textColor = .labelColor
        view.backgroundColor = .textBackgroundColor
        view.setAccessibilityIdentifier("apiDebug.response.body")
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView, view.string != text else { return }
        view.string = text
        view.scrollToBeginningOfDocument(nil)
    }
}
