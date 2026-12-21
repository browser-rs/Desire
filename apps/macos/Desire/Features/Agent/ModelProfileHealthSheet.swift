import SwiftUI

/// 模型服务健康 Sheet（v0.9.42 A-13）：只读诊断，显式批量检查。
struct ModelProfileHealthSheet: View {
    @ObservedObject var store: AgentPreferenceStore
    @ObservedObject private var health = ModelProfileHealthStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false
    @State private var errorText: String?

    private var payload: [String: Any] {
        ModelProfileHealthService.payload(store: store)
    }

    private var rows: [[String: Any]] {
        payload["results"] as? [[String: Any]] ?? []
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "waveform.path.ecg",
            title: String(localized: "Model Service Health"),
            subtitle: String(localized: "Checks connectivity only. Never switches services, saves keys or shows response bodies."),
            width: 700,
            height: 540,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("agent.health.close")
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if let warning = health.loadWarning, !warning.isEmpty {
                        DesireSheetNotice(
                            kind: .warning,
                            message: String(format: String(localized: "Saved health file warning: %@"), warning))
                            .accessibilityIdentifier("agent.health.warning")
                    }
                    if let errorText {
                        DesireSheetNotice(kind: .error, message: errorText)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("agent.health.error")
                    }
                    if rows.isEmpty {
                        DesireSheetEmptyState(
                            symbol: "server.rack",
                            title: String(localized: "No model services configured."))
                    } else {
                        VStack(spacing: 5) {
                            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                                rowView(row)
                                    .accessibilityIdentifier("agent.health.row.\(index)")
                            }
                        }
                    }
                    Text(String(localized: "Checks run only when you press Check All; results are stored locally without keys or response content."))
                        .font(.caption2).foregroundStyle(.tertiary)
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Button(String(localized: "Check All")) { checkAll() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(busy || store.profiles.isEmpty)
                        .accessibilityIdentifier("agent.health.checkAll")
                    if busy { ProgressView().controlSize(.small) }
                    Spacer()
                    Text(String(format: String(localized: "%lld service(s)"), Int64(rows.count)))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
        )
        .accessibilityIdentifier("agent.health.sheet")
    }

    @ViewBuilder
    private func rowView(_ row: [String: Any]) -> some View {
        let name = row["name"] as? String ?? ""
        let host = row["host"] as? String ?? ""
        let model = row["model"] as? String ?? ""
        let category = row["category"] as? String ?? "unchecked"
        let hasKey = row["hasKey"] as? Bool ?? false
        let stale = row["stale"] as? Bool ?? false
        let active = row["active"] as? Bool ?? false
        let fallback = row["fallback"] as? Bool ?? false
        let bypass = row["bypass"] as? Bool ?? false
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon(category: category, stale: stale))
                .font(.system(size: 13))
                .foregroundStyle(color(category: category, stale: stale))
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(name).font(.system(size: 12, weight: active ? .semibold : .regular))
                        .lineLimit(1)
                    if active {
                        Text(String(localized: "Active"))
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.tint)
                    }
                    if fallback {
                        Text(String(localized: "Fallback"))
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.orange)
                    }
                    if bypass {
                        Text(String(localized: "Bypass"))
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                Text("\(host) · \(model.isEmpty ? String(localized: "no model") : model) · \(row["format"] as? String ?? "openai")")
                    .font(.system(size: 10.5)).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 2) {
                HStack(spacing: 5) {
                    Text(category)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(color(category: category, stale: stale))
                    if stale {
                        Text(String(localized: "STALE"))
                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(.orange)
                    }
                }
                HStack(spacing: 6) {
                    Text(hasKey ? String(localized: "Key saved") : String(localized: "No key"))
                        .font(.system(size: 9)).foregroundStyle(hasKey ? Color.secondary : Color.orange)
                    if let status = row["httpStatus"] as? Int {
                        Text("HTTP \(status)").font(.system(size: 9, design: .monospaced)).foregroundStyle(.tertiary)
                    }
                    if let latency = row["latencyMs"] as? Int {
                        Text("\(latency) ms").font(.system(size: 9, design: .monospaced)).foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5))
    }

    private func icon(category: String, stale: Bool) -> String {
        if stale { return "clock.badge.exclamationmark" }
        switch category {
        case "ok": return "checkmark.circle.fill"
        case "unchecked": return "circle.dashed"
        default: return "exclamationmark.triangle.fill"
        }
    }

    private func color(category: String, stale: Bool) -> Color {
        if stale { return .orange }
        if category == "ok" { return .green }
        if category == "unchecked" { return .secondary }
        if ["missing-key", "invalid-config"].contains(category) { return .orange }
        return .red
    }

    private func checkAll() {
        busy = true
        errorText = nil
        Task { @MainActor in
            defer { busy = false }
            let out = await ModelProfileHealthService.check(store: store)
            if (out["ok"] as? Bool) != true {
                errorText = out["error"] as? String ?? "Error: check-failed"
            }
        }
    }
}

/// 离屏快照夹具（`modelprofilehealth`）。
struct ModelProfileHealthFixtureView: View {
    private let rows: [[String: Any]] = [
        ["name": "OpenAI", "host": "api.openai.com", "model": "gpt-4o", "format": "openai",
         "category": "ok", "hasKey": true, "active": true, "fallback": false, "bypass": false,
         "stale": false, "httpStatus": 200, "latencyMs": 182],
        ["name": "DeepSeek", "host": "api.deepseek.com", "model": "deepseek-chat", "format": "openai",
         "category": "timeout", "hasKey": true, "active": false, "fallback": true, "bypass": false,
         "stale": false, "latencyMs": 8000],
        ["name": "My gateway", "host": "gateway.example", "model": "local", "format": "openai",
         "category": "missing-key", "hasKey": false, "active": false, "fallback": false, "bypass": false,
         "stale": false],
        ["name": "Old endpoint", "host": "legacy.example", "model": "old", "format": "anthropic",
         "category": "unauthorized", "hasKey": true, "active": false, "fallback": false, "bypass": true,
         "stale": true, "httpStatus": 401, "latencyMs": 240],
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "waveform.path.ecg").foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Model Service Health")).font(.headline)
                    Text(String(localized: "Checks connectivity only. Never switches services, saves keys or shows response bodies."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(String(localized: "Close")) {}
                    .buttonStyle(.bordered).controlSize(.small)
            }
            HStack {
                Button(String(localized: "Check All")) {}
                    .buttonStyle(.bordered).controlSize(.small)
                Spacer()
                Text(String(format: String(localized: "%lld service(s)"), Int64(rows.count)))
                    .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(.secondary)
            }
            VStack(spacing: 4) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 10) {
                        Image(systemName: (row["category"] as? String) == "ok" ? "checkmark.circle.fill"
                              : (row["category"] as? String) == "missing-key" ? "exclamationmark.triangle.fill"
                              : "exclamationmark.triangle")
                            .foregroundStyle((row["category"] as? String) == "ok" ? Color.green
                                             : (row["category"] as? String) == "timeout" ? Color.red : Color.orange)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(row["name"] as? String ?? "").font(.system(size: 12, weight: .medium))
                            Text("\(row["host"] as? String ?? "") · \(row["model"] as? String ?? "")")
                                .font(.system(size: 10.5)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text((row["category"] as? String ?? "").uppercased())
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle((row["category"] as? String) == "ok" ? Color.green : Color.orange)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 6)
                        .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(width: 680, height: 460)
        .accessibilityIdentifier("agent.health.sheet")
    }
}
