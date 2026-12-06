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
                SendTo.agentDraft(
                    "Investigate this request: \(method) \(status) \(event.url ?? event.host) — \(event.totalBytes) bytes, \(event.ms) ms, blocked=\(event.blocked), mocked=\(event.mocked).")
            }
            Button(String(localized: "Mock This URL")) {
                addMock(for: event)
            }
            Button(String(localized: "Don't Inspect This Host")) {
                exclude(event.host)
            }
        }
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
