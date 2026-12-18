import SwiftUI

/// MCP 工具清单审查 Sheet（v0.9.40 A-11）。
struct MCPToolInventorySheet: View {
    let serverName: String
    private let injected: [String: Any]?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent
    @State private var summary: [String: Any]
    @State private var message: String?
    @State private var showAcceptConfirm = false

    init(serverName: String, injected: [String: Any]? = nil) {
        self.serverName = serverName
        self.injected = injected
        _summary = State(initialValue: injected ?? [:])
    }

    private var changes: [[String: Any]] {
        (summary["changes"] as? [[String: Any]]) ?? []
    }

    private var pending: Bool {
        (summary["pending"] as? Bool) ?? !changes.isEmpty
    }

    private var counts: [String: Any] {
        (summary["counts"] as? [String: Any]) ?? [:]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            baselineRow
            if let message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("mcp.inventory.message")
            }
            if summary.isEmpty {
                Text(String(localized: "Loading tool inventory…"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if changes.isEmpty {
                emptyState
            } else {
                changeList
            }
            footer
        }
        .padding(16)
        .frame(width: 680, height: 520)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("mcp.inventory.sheet")
        .task {
            if injected == nil { refresh() }
        }
        .alert(String(localized: "Accept current tools as baseline?"), isPresented: $showAcceptConfirm) {
            Button(String(localized: "Accept Baseline"), role: .destructive) {
                accept()
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "This only updates the local comparison baseline. It does not enable, disable, or approve any tools or change approvals."))
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "list.bullet.rectangle")
                .foregroundStyle(appAccent)
            VStack(alignment: .leading, spacing: 1) {
                Text(String(localized: "MCP Tool Inventory"))
                    .font(.headline)
                Text(serverName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button(String(localized: "Close")) { dismiss() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .keyboardShortcut(.cancelAction)
        }
    }

    private var baselineRow: some View {
        HStack(spacing: 8) {
            Text(String(format: String(localized: "Baseline %@ · Latest %@ · %lld tools"),
                        dateText(summary["baselineAt"]),
                        dateText(summary["latestAt"]),
                        Int64((summary["toolCount"] as? Int) ?? 0)))
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("mcp.inventory.baseline")
            if (summary["truncated"] as? Bool) == true {
                Text(String(localized: "truncated"))
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
            Spacer()
            if pending {
                Text(String(format: String(localized: "%lld change(s)"), Int64(changes.count)))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.orange)
            } else if !summary.isEmpty {
                Text(String(localized: "No changes since baseline"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.green)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 22))
                .foregroundStyle(.green)
            Text(String(localized: "No tool changes detected."))
                .font(.system(size: 12, weight: .semibold))
            Text(String(localized: "The server's current tool names, schemas, descriptions and annotation risks match the saved baseline."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var changeList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(Array(changes.enumerated()), id: \.offset) { _, row in
                    changeRow(row)
                }
            }
            .padding(2)
        }
        .accessibilityIdentifier("mcp.inventory.list")
    }

    private func changeRow(_ row: [String: Any]) -> some View {
        let tool = (row["tool"] as? String) ?? ""
        let kinds = (row["kinds"] as? [String]) ?? []
        let direction = row["riskDirection"] as? String
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon(for: kinds, direction: direction))
                .font(.system(size: 11))
                .foregroundStyle(color(for: kinds, direction: direction))
                .frame(width: 14)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(tool)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                    ForEach(Array(kinds.enumerated()), id: \.offset) { _, kind in
                        Text(kindLabel(kind))
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(color(for: [kind], direction: direction))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(color(for: [kind], direction: direction).opacity(0.12)))
                    }
                    Spacer(minLength: 0)
                }
                if kinds.contains("risk-changed") {
                    HStack(spacing: 5) {
                        Text("\(riskLabel(row["fromRisk"] as? String)) → \(riskLabel(row["toRisk"] as? String))")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                        if let direction {
                            Text(directionLabel(direction))
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(direction == "increased" ? Color.red
                                                 : (direction == "decreased" ? Color.green : Color.orange))
                        }
                    }
                }
            }
        }
        .padding(7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
        .accessibilityIdentifier("mcp.inventory.row.\(tool)")
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if pending {
                Text(String(format: String(localized: "%lld added · %lld removed · %lld schema · %lld description · %lld risk"),
                            Int64((counts["added"] as? Int) ?? 0),
                            Int64((counts["removed"] as? Int) ?? 0),
                            Int64((counts["schemaChanged"] as? Int) ?? 0),
                            Int64((counts["descriptionChanged"] as? Int) ?? 0),
                            Int64((counts["riskChanged"] as? Int) ?? 0)))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if injected == nil {
                Button(String(localized: "Refresh")) {
                    refresh()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            Button(String(localized: "Accept Current as Baseline…")) {
                showAcceptConfirm = true
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(injected != nil || !pending)
            .accessibilityIdentifier("mcp.inventory.accept")
            Button(String(localized: "Close")) { dismiss() }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
    }

    // MARK: - Actions

    private func refresh() {
        let result = MCPToolInventoryService.payload(serverName: serverName)
        guard result["ok"] as? Bool == true else {
            message = (result["message"] as? String)
                ?? MCPToolInventoryService.message(for: (result["code"] as? String) ?? "invalid-input")
            return
        }
        let servers = (result["servers"] as? [[String: Any]]) ?? []
        if let row = servers.first(where: {
            (($0["server"] as? String) ?? "").caseInsensitiveCompare(serverName) == .orderedSame
        }) ?? servers.first {
            summary = row
            message = nil
        } else {
            summary = [:]
            message = MCPToolInventoryService.message(for: "server-not-found")
        }
    }

    private func accept() {
        let result = MCPToolInventoryService.acceptPayload(
            serverName: serverName, confirm: true)
        if result["ok"] as? Bool == true {
            message = String(localized: "Current tools accepted as the new baseline. No tool settings were changed.")
            refresh()
        } else {
            message = (result["message"] as? String)
                ?? MCPToolInventoryService.message(for: (result["code"] as? String) ?? "invalid-input")
        }
    }

    // MARK: - Presentation

    private func kindLabel(_ raw: String) -> String {
        switch raw {
        case "added": return String(localized: "Added")
        case "removed": return String(localized: "Removed")
        case "schema-changed": return String(localized: "Schema changed")
        case "description-changed": return String(localized: "Description changed")
        case "risk-changed": return String(localized: "Risk changed")
        default: return raw
        }
    }

    private func riskLabel(_ raw: String?) -> String {
        switch raw {
        case "readonly": return String(localized: "Read-only")
        case "sideEffect": return String(localized: "Asks once")
        case "dangerous": return String(localized: "Asks every time")
        default: return raw ?? "—"
        }
    }

    private func directionLabel(_ raw: String) -> String {
        switch raw {
        case "increased": return String(localized: "Risk increased")
        case "decreased": return String(localized: "Risk decreased")
        default: return String(localized: "Risk changed")
        }
    }

    private func icon(for kinds: [String], direction: String?) -> String {
        if kinds.contains("risk-changed") {
            return direction == "increased" ? "exclamationmark.triangle.fill" : "arrow.triangle.2.circlepath"
        }
        if kinds.contains("added") { return "plus.circle.fill" }
        if kinds.contains("removed") { return "minus.circle" }
        return "pencil.circle"
    }

    private func color(for kinds: [String], direction: String?) -> Color {
        if kinds.contains("risk-changed") {
            if direction == "increased" { return .red }
            if direction == "decreased" { return .green }
            return .orange
        }
        if kinds.contains("removed") { return .red }
        if kinds.contains("added") { return .green }
        return .orange
    }

    private func dateText(_ raw: Any?) -> String {
        let seconds: Double?
        if let value = raw as? Double { seconds = value }
        else if let value = raw as? NSNumber { seconds = value.doubleValue }
        else { seconds = nil }
        guard let seconds else { return "—" }
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: Date(timeIntervalSince1970: seconds))
    }
}

/// 离屏快照夹具（`mcptoolinventory`）：固定 added/removed/schema/description/risk 变更。
struct MCPToolInventoryFixtureView: View {
    private let fixture: [String: Any] = [
        "server": "local-http", "serverID": "11111111-1111-4111-8111-111111111111",
        "baselineAt": 1_800_000_000.0, "latestAt": 1_800_086_400.0,
        "toolCount": 5, "baselineCount": 4, "truncated": false, "pending": true,
        "counts": ["added": 1, "removed": 1, "schemaChanged": 1,
                   "descriptionChanged": 1, "riskChanged": 1, "riskIncreased": 1],
        "changes": [
            ["tool": "newTool", "kinds": ["added"], "toRisk": "sideEffect"],
            ["tool": "legacyTool", "kinds": ["removed"], "fromRisk": "sideEffect"],
            ["tool": "search", "kinds": ["schema-changed", "description-changed"],
             "fromRisk": "readonly", "toRisk": "readonly"],
            ["tool": "writeThing", "kinds": ["risk-changed"],
             "fromRisk": "readonly", "toRisk": "dangerous", "riskDirection": "increased"],
        ],
    ]

    var body: some View {
        MCPToolInventorySheet(serverName: "local-http", injected: fixture)
    }
}
