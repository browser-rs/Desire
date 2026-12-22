import AppKit
import SwiftUI

/// SSE / WebSocket transcript with live status, auto-scroll and WS composer.
struct APIDebugStreamView: View {
    @ObservedObject var store: APIDebugStore
    @Environment(\.appAccent) private var appAccent: Color
    @State private var message = ""

    private var tab: APIDebugWorkspaceTab { store.activeTab }
    private var isWebSocket: Bool { tab.request.protocolKind == .websocket }
    private var items: [APIDebugStreamItem] { tab.streamItems }

    var body: some View {
        VStack(spacing: 0) {
            header
            if let error = tab.errorMessage {
                errorBanner(error)
            }
            Divider().opacity(0.5)
            streamList
            if isWebSocket {
                Divider().opacity(0.5)
                composer
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(APIDebugDesign.panelBackground)
        .accessibilityIdentifier("apiDebug.streamView")
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: isWebSocket ? "bolt.horizontal.circle" : "dot.radiowaves.left.and.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(appAccent)
            Text(isWebSocket ? String(localized: "WebSocket") : String(localized: "Event Stream"))
                .font(.system(size: 12, weight: .semibold))
            connectionBadge
            if !isWebSocket, let response = tab.response {
                Text(verbatim: "\(response.statusCode) \(response.statusText)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(APIDebugDesign.statusColor(response.statusCode))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule().fill(APIDebugDesign.statusColor(response.statusCode).opacity(0.14))
                    )
            }
            Spacer(minLength: 8)
            if !items.isEmpty {
                Text(String(format: String(localized: "%lld messages"), items.count))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
                Button {
                    copyTranscript()
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help(String(localized: "Copy transcript"))
                .accessibilityIdentifier("apiDebug.stream.copy")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(APIDebugDesign.surfaceBackground)
    }

    private var connectionBadge: some View {
        let connected = tab.streamConnected
        let streaming = tab.isStreaming
        let color: Color = connected ? .green : (streaming ? .orange : .secondary)
        let label: String = connected
            ? String(localized: "Connected")
            : (streaming ? String(localized: "Connecting…") : String(localized: "Disconnected"))
        return HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(verbatim: label)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(color)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(Capsule().fill(color.opacity(0.12)))
    }

    private var streamList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if items.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: isWebSocket ? "bolt.horizontal.circle" : "dot.radiowaves.left.and.right")
                            .font(.system(size: 22, weight: .light))
                            .foregroundStyle(.tertiary)
                        Text(isWebSocket
                             ? String(localized: "Connect to a WebSocket server, then send and receive messages here.")
                             : String(localized: "Connect to an SSE endpoint to see events as they stream in."))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(24)
                } else {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(items) { item in
                            streamRow(item)
                                .id(item.id)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 8)
                }
            }
            .onChange(of: items.count) { _, _ in
                guard let last = items.last else { return }
                withAnimation(.easeOut(duration: 0.12)) {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(APIDebugDesign.codeBackground.opacity(0.55))
        .accessibilityIdentifier("apiDebug.stream.list")
    }

    private func streamRow(_ item: APIDebugStreamItem) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Text(verbatim: item.timestamp.formatted(date: .omitted, time: .standard))
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(.tertiary)
                .frame(width: 70, alignment: .leading)
            Text(verbatim: streamKindTitle(item.kind))
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(streamKindColor(item.kind))
                .frame(width: 52, alignment: .leading)
            Text(verbatim: item.text)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(item.kind == .error ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(item.kind == .error ? Color.red.opacity(0.06) : Color.clear)
        )
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
                Text(verbatim: "JSON / Text")
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(String(localized: "Messages are sent as UTF-8 text."))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
            }
            HStack(alignment: .bottom, spacing: 7) {
                TextField(String(localized: "Message to send"), text: $message, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11, design: .monospaced))
                    .lineLimit(1...4)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(APIDebugDesign.fieldBackground)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(APIDebugDesign.border, lineWidth: 0.5)
                    )
                    .accessibilityIdentifier("apiDebug.ws.input")
                Button {
                    sendWebSocket()
                } label: {
                    Label(String(localized: "Send Message"), systemImage: "paperplane.fill")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .tint(appAccent)
                .disabled(!tab.streamConnected || message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("apiDebug.ws.send")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(APIDebugDesign.surfaceBackground)
    }

    private func sendWebSocket() {
        guard tab.streamConnected else { return }
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.sendWebSocketMessage(trimmed)
        message = ""
    }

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

    private func copyTranscript() {
        let text = items.map { item in
            "[\(item.kind.rawValue)] \(item.text)"
        }.joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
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
        case .received: return .green
        case .error: return .red
        case .closed: return .secondary
        }
    }
}
