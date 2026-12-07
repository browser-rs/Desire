import AppKit
import SwiftUI

/// 网络检查器（v0.8.98）：本地代理最近请求的可浏览列表。
///
/// 数据来自 `LocalProxy.events`（内存，上限 200 条）；不新增持久化。
struct NetworkInspectorView: View {
    @ObservedObject private var proxy = LocalProxy.shared
    @Environment(\.appAccent) private var appAccent: Color
    @Environment(\.dismiss) private var dismiss
    @State private var filter = ""
    @State private var blockedOnly = false
    @State private var mockedOnly = false
    @State private var expanded: Set<UUID> = []
    @State private var editingBodyID: Int?
    @State private var editingBody = ""

    private var filtered: [ProxyEvent] {
        proxy.events.filter { event in
            let matchesText = filter.isEmpty
                || event.host.localizedCaseInsensitiveContains(filter)
                || (event.url ?? "").localizedCaseInsensitiveContains(filter)
            return matchesText
                && (!blockedOnly || event.blocked)
                && (!mockedOnly || event.mocked)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "network")
                    .font(.system(size: 15, weight: .medium))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Network Inspector")
                        .font(.system(size: 14, weight: .semibold))
                    Text("Requests seen by the local proxy.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(proxy.requests) requests · \(proxy.blocked) blocked · \(proxy.mocked) mocked")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            .padding(14)

            Divider()

            HStack(spacing: 10) {
                TextField("Filter by host or URL", text: $filter)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 260)
                Toggle("Blocked only", isOn: $blockedOnly)
                    .toggleStyle(.checkbox)
                Toggle("Mocks only", isOn: $mockedOnly)
                    .toggleStyle(.checkbox)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)

            Divider()

            if !proxy.pendingBreakpoints.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "pause.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.orange)
                        Text("Paused by a breakpoint")
                            .font(.system(size: 11, weight: .semibold))
                        Text("\(proxy.pendingBreakpoints.count)")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    ForEach(proxy.pendingBreakpoints) { item in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Text(item.method.isEmpty ? "-" : item.method)
                                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                Text(item.host)
                                    .font(.system(size: 11, weight: .medium))
                                Text(item.url)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Button("Allow") {
                                    proxy.resolveBreakpoint(id: item.id, action: "allow")
                                }
                                .controlSize(.mini)
                                Button("Block") {
                                    proxy.resolveBreakpoint(id: item.id, action: "block")
                                }
                                .controlSize(.mini)
                                Button("Mock") {
                                    proxy.resolveBreakpoint(id: item.id, action: "mock")
                                }
                                .controlSize(.mini)
                            }
                            if editingBodyID == item.id {
                                // 体改写作图（v0.9.0 件 6）：请求体预填（≤32KB 预览），
                                // 响应体改写用同一编辑框——上游体整体丢弃。
                                TextEditor(text: $editingBody)
                                    .font(.system(size: 10, design: .monospaced))
                                    .frame(height: 64)
                                    .overlay(RoundedRectangle(cornerRadius: 6)
                                        .stroke(.secondary.opacity(0.3)))
                                HStack(spacing: 8) {
                                    Button("Rewrite request") {
                                        proxy.resolveBreakpoint(id: item.id, action: "modify",
                                                                requestBody: editingBody)
                                        editingBodyID = nil
                                    }
                                    Button("Rewrite response") {
                                        proxy.resolveBreakpoint(id: item.id, action: "modify",
                                                                responseBody: editingBody)
                                        editingBodyID = nil
                                    }
                                    Button("Cancel") { editingBodyID = nil }
                                    Spacer()
                                }
                                .controlSize(.mini)
                            } else {
                                HStack(spacing: 6) {
                                    if item.requestBody.isEmpty {
                                        Text("No body preview (chunked or over 64 KB)")
                                    } else {
                                        Text("Body: \(item.requestBody.count) chars\(item.requestBodyTruncated ? " (truncated)" : "")")
                                    }
                                    Button("Edit body") {
                                        editingBody = item.requestBody
                                        editingBodyID = item.id
                                    }
                                    Spacer()
                                }
                                .font(.system(size: 9.5))
                                .foregroundStyle(.secondary)
                                .controlSize(.mini)
                            }
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                Divider()
            }

            if filtered.isEmpty {
                VStack(spacing: 6) {
                    Text("No traffic yet.")
                        .font(.system(size: 12, weight: .medium))
                    Text("Turn on the local proxy and reload a page.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(filtered) { event in
                            row(event)
                            Divider().opacity(0.4)
                        }
                    }
                    .padding(.horizontal, 14)
                }
            }

            Divider()

            HStack {
                Text("\(filtered.count) shown")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Copy JSON") { copyJSON() }
                Button("Clear") { proxy.resetCounters() }
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 660, height: 500)
    }

    private func row(_ event: ProxyEvent) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(event.at.formatted(.dateTime.hour().minute().second()))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
                if !event.method.isEmpty {
                    Text(event.method)
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Text(event.host)
                    .font(.system(size: 11.5, weight: .medium))
                if event.status > 0 {
                    Text("\(event.status)")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(event.status >= 400 ? .red : .secondary)
                }
                Text(event.kind)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                if event.blocked {
                    badge("blocked", color: .red)
                }
                if event.mocked {
                    badge("mocked", color: appAccent)
                }
                Spacer()
                Text("\(event.totalBytes) B · \(event.ms) ms")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            if let url = event.url {
                Text(url)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if event.requestBody != nil || event.responseBody != nil || event.requestHeaders != nil {
                Button(expanded.contains(event.id)
                       ? String(localized: "Hide details")
                       : String(localized: "Headers & Body")) {
                    if expanded.contains(event.id) {
                        expanded.remove(event.id)
                    } else {
                        expanded.insert(event.id)
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(appAccent)
            }
            if expanded.contains(event.id) {
                details(event)
            }
        }
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .contextMenu {
            if let url = event.url {
                Button("Copy URL") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(url, forType: .string)
                }
            }
            Button(String(localized: "Ask the Agent")) {
                let method = event.method.isEmpty ? "-" : event.method
                let status = event.status > 0 ? "\(event.status)" : "-"
                var prompt = "Investigate this request: \(method) \(status) \(event.url ?? event.host) — \(event.totalBytes) bytes, \(event.ms) ms, blocked=\(event.blocked), mocked=\(event.mocked)."
                if let body = event.requestBody, !body.isEmpty {
                    prompt += "\nRequest body: \(String(body.prefix(2000)))"
                }
                if let body = event.responseBody, !body.isEmpty {
                    prompt += "\nResponse body: \(String(body.prefix(2000)))"
                }
                SendTo.agentDraft(prompt)
            }
            if event.url != nil {
                Button(String(localized: "Copy as cURL")) { copyCurl(event) }
            }
            Button(String(localized: "Mock This URL")) {
                addMock(for: event)
            }
            Button(String(localized: "Don't Inspect This Host")) {
                exclude(event.host)
            }
        }
    }

    private func details(_ event: ProxyEvent) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let headers = event.requestHeaders, !headers.isEmpty {
                detailSection(String(localized: "Request headers"), headers)
            }
            if let body = event.requestBody, !body.isEmpty {
                detailSection(String(localized: "Request body"), body)
            }
            if let body = event.responseBody, !body.isEmpty {
                detailSection(String(localized: "Response body"), body)
            }
            if event.bodyTruncated {
                Text("Body capture is truncated at 32 KB.")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 2)
    }

    private func detailSection(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(text)
                .font(.system(size: 9.5, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 4).fill(.quaternary.opacity(0.4)))
        }
    }

    private func copyCurl(_ event: ProxyEvent) {
        func shell(_ value: String) -> String {
            "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }
        var parts = ["curl -sS"]
        if !event.method.isEmpty {
            parts.append("-X \(event.method)")
        }
        if let headers = event.requestHeaders {
            for line in headers.split(separator: "\r\n") {
                if line.lowercased().hasPrefix("host:") { continue }
                parts.append("-H " + shell(String(line)))
            }
        }
        if let body = event.requestBody, !body.isEmpty {
            parts.append("--data-binary " + shell(body))
        }
        if let url = event.url {
            parts.append(shell(url))
        }
        let command = parts[0] + " \\\n  " + parts.dropFirst().joined(separator: " \\\n  ")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 8.5, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(Capsule().fill(color.opacity(0.12)))
    }

    private func copyJSON() {
        guard let data = try? JSONSerialization.data(
                withJSONObject: filtered.map(\.jsonObject),
                options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func addMock(for event: ProxyEvent) {
        let matcher = event.mockMatcher
        guard !matcher.isEmpty else { return }
        var settings = LocalProxyStore.load()
        guard !settings.mocks.contains(where: { $0.urlContains == matcher }) else { return }
        settings.mocks.append(LocalProxySettings.MockRule(
            urlContains: matcher, status: 200,
            contentType: "application/json", body: "{}"))
        Task { await LocalProxy.shared.update(settings) }
    }

    private func exclude(_ host: String) {
        guard !host.isEmpty else { return }
        var settings = LocalProxyStore.load()
        guard !settings.mitmExcludeHosts.contains(host) else { return }
        settings.mitmExcludeHosts.append(host)
        Task { await LocalProxy.shared.update(settings) }
    }
}
