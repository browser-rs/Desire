import SwiftUI

/// DPP 适配包历史差异与回滚预检 Sheet（v0.9.40 F-11，只读）。
struct DPPAdapterHistoryDiffSheet: View {
    let adapterName: String
    let targetID: String
    private let injected: [String: Any]?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent
    @State private var payload: [String: Any]
    @State private var message: String?

    init(adapterName: String, targetID: String, injected: [String: Any]? = nil) {
        self.adapterName = adapterName
        self.targetID = targetID
        self.injected = injected
        _payload = State(initialValue: injected ?? [:])
    }

    private var riskFlags: [[String: Any]] {
        (payload["riskFlags"] as? [[String: Any]]) ?? []
    }

    private var metadata: [[String: Any]] {
        (payload["metadata"] as? [[String: Any]]) ?? []
    }

    private var protocolPayload: [String: Any] {
        (payload["protocol"] as? [String: Any]) ?? [:]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("dpp.adapter.history.diff.message")
            }
            if payload.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                riskSection
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        metadataSection
                        namedSection(String(localized: "Hosts"), payload["hosts"])
                        namedSection(String(localized: "Path Prefixes"), payload["pathPrefixes"])
                        protocolSection
                        downloadSection
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(2)
                }
                .accessibilityIdentifier("dpp.adapter.history.diff.content")
            }
            HStack {
                Text(String(localized: "Read-only comparison. Restoring still uses the history list's Restore action with its confirmation and pin checks."))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                if injected == nil {
                    Button(String(localized: "Refresh")) { refresh() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(width: 700, height: 570)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("dpp.adapter.history.diff.sheet")
        .task { if injected == nil { refresh() } }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.left.arrow.right.square")
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(String(localized: "Adapter History Diff"))
                    .font(.headline)
                Text("\(adapterName) · \((payload["baseLabel"] as? String) ?? "current") → \((payload["targetLabel"] as? String) ?? targetID)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if let truncated = payload["truncated"] as? Bool, truncated {
                Text(String(localized: "truncated"))
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
    }

    private var riskSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            if riskFlags.isEmpty {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.green)
                    Text(String(localized: "No risk flags"))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                    Text(String(localized: "Review before restore"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.orange)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(Array(riskFlags.enumerated()), id: \.offset) { _, flag in
                            let code = (flag["code"] as? String) ?? ""
                            let severity = (flag["severity"] as? String) ?? "info"
                            VStack(alignment: .leading, spacing: 1) {
                                Text(code)
                                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                let detail = (flag["detail"] as? String) ?? ""
                                if !detail.isEmpty {
                                    Text(detail)
                                        .font(.system(size: 8.5))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 5)
                                .fill((severity == "warning" ? Color.orange : Color.secondary).opacity(0.12)))
                        }
                    }
                }
            }
        }
        .accessibilityIdentifier("dpp.adapter.history.diff.risks")
    }

    @ViewBuilder
    private var metadataSection: some View {
        let sourceChanged = (payload["sourceURLChanged"] as? Bool) == true
        if !metadata.isEmpty || sourceChanged {
            sectionTitle(String(localized: "Metadata"))
            ForEach(Array(metadata.enumerated()), id: \.offset) { _, row in
                let field = (row["field"] as? String) ?? ""
                let before = (row["before"] as? String) ?? ""
                let after = (row["after"] as? String) ?? ""
                diffLine("~", "\(field): \(before) → \(after)", color: .secondary)
            }
            if sourceChanged {
                diffLine("~", String(localized: "sourceURL changed"), color: .secondary)
            }
        }
    }

    @ViewBuilder
    private var protocolSection: some View {
        let scalars = (protocolPayload["scalars"] as? [[String: Any]]) ?? []
        let views = protocolPayload["views"]
        let pages = protocolPayload["pages"]
        let sections = protocolPayload["sections"]
        let signals = protocolPayload["signals"]
        let events = protocolPayload["events"]
        let auth = protocolPayload["auth"]
        let context = protocolPayload["context"]
        let actions = protocolPayload["actions"]
        let ignore = protocolPayload["ignore"]
        let hasContent = !scalars.isEmpty || [views, pages, sections, signals, events, auth, context, actions, ignore].contains { raw in
            guard let dict = raw as? [String: Any] else { return false }
            return !((dict["added"] as? [String]) ?? []).isEmpty
                || !((dict["removed"] as? [String]) ?? []).isEmpty
                || !((dict["changed"] as? [String]) ?? []).isEmpty
        }
        if hasContent {
            sectionTitle(String(localized: "Protocol"))
            ForEach(Array(scalars.enumerated()), id: \.offset) { _, row in
                let field = (row["field"] as? String) ?? ""
                let before = (row["before"] as? String) ?? ""
                let after = (row["after"] as? String) ?? ""
                diffLine("~", "\(field): \(before) → \(after)", color: .secondary)
            }
            namedSection(String(localized: "Views"), views)
            namedSection(String(localized: "Pages"), pages)
            namedSection(String(localized: "Sections"), sections)
            namedSection(String(localized: "Signals"), signals)
            namedSection(String(localized: "Events"), events)
            namedSection(String(localized: "Auth"), auth)
            namedSection(String(localized: "Context"), context)
            namedSection(String(localized: "Actions"), actions)
            namedSection(String(localized: "Ignore"), ignore)
        }
    }

    @ViewBuilder
    private var downloadSection: some View {
        let download = (payload["download"] as? [String: Any]) ?? [:]
        if (download["changed"] as? Bool) == true {
            sectionTitle(String(localized: "Download"))
            diffLine("~", String(localized: "Download rules changed"), color: .orange)
            let fields = (download["fields"] as? [[String: Any]]) ?? []
            ForEach(Array(fields.enumerated()), id: \.offset) { _, row in
                let field = (row["field"] as? String) ?? ""
                let before = (row["before"] as? String) ?? ""
                let after = (row["after"] as? String) ?? ""
                diffLine("~", "\(field): \(before) → \(after)", color: .secondary)
            }
        }
    }

    @ViewBuilder
    private func namedSection(_ title: String, _ raw: Any?) -> some View {
        let dict = (raw as? [String: Any]) ?? [:]
        let added = (dict["added"] as? [String]) ?? []
        let removed = (dict["removed"] as? [String]) ?? []
        let changed = (dict["changed"] as? [String]) ?? []
        let truncated = (dict["truncated"] as? Bool) ?? false
        if !added.isEmpty || !removed.isEmpty || !changed.isEmpty {
            sectionTitle(title, truncated: truncated)
            ForEach(Array(added.enumerated()), id: \.offset) { _, item in
                diffLine("+", item, color: .green)
            }
            ForEach(Array(removed.enumerated()), id: \.offset) { _, item in
                diffLine("−", item, color: .red)
            }
            ForEach(Array(changed.enumerated()), id: \.offset) { _, item in
                diffLine("~", item, color: .orange)
            }
        }
    }

    private func sectionTitle(_ title: String, truncated: Bool = false) -> some View {
        HStack(spacing: 5) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
            if truncated {
                Text(String(localized: "truncated"))
                    .font(.system(size: 9))
                    .foregroundStyle(.orange)
            }
        }
        .padding(.top, 2)
    }

    private func diffLine(_ marker: String, _ text: String, color: Color) -> some View {
        HStack(alignment: .top, spacing: 5) {
            Text(marker)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(color)
                .frame(width: 10)
            Text(text)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.primary)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 1)
    }

    private func refresh() {
        let result = DPPAdapterHistoryDiffService.payload(
            name: adapterName, targetID: targetID, base: nil)
        if result["ok"] as? Bool == true {
            payload = result
            message = nil
        } else {
            let code = (result["code"] as? String) ?? "invalid-input"
            message = (result["message"] as? String)
                ?? DPPAdapterHistoryDiffService.message(for: code)
        }
    }
}

/// 离屏快照夹具（`dppadapterhistorydiff`）：固定差异/风险标记在 init 备好。
struct DPPAdapterHistoryDiffFixtureView: View {
    private let fixture: [String: Any] = [
        "ok": true, "name": "Discourse", "base": "current", "baseLabel": "Current",
        "targetID": "backup-20261218-154000-1234abcd",
        "targetLabel": "backup-20261218-154000-1234abcd",
        "baseVersion": 1, "targetVersion": 2, "sourceURLChanged": false,
        "metadata": [
            ["field": "version", "before": "1", "after": "2"],
            ["field": "opsVersion", "before": "1", "after": "2"],
            ["field": "notes", "before": "旧版说明", "after": "新版说明"],
        ],
        "hosts": ["added": ["juejin.cn"], "removed": [], "changed": [], "truncated": false],
        "pathPrefixes": ["added": [], "removed": ["/entry/"], "changed": [], "truncated": false],
        "protocol": [
            "scalars": [["field": "profile", "before": "ops", "after": "ops"]],
            "views": ["added": [], "removed": [], "changed": ["postList"], "truncated": false],
            "pages": ["added": [], "removed": [], "changed": [], "truncated": false],
            "sections": ["added": [], "removed": [], "changed": [], "truncated": false],
            "signals": ["added": [], "removed": [], "changed": [], "truncated": false],
            "events": ["added": [], "removed": [], "changed": [], "truncated": false],
            "auth": ["added": [], "removed": [], "changed": [], "truncated": false],
            "context": ["added": [], "removed": [], "changed": [], "truncated": false],
            "actions": ["added": ["followUser"], "removed": [], "changed": ["likePost"], "truncated": false],
            "ignore": ["added": [], "removed": [], "changed": [], "truncated": false],
        ],
        "download": [
            "changed": true,
            "fields": [
                ["field": "allowedExtensions", "before": "[\"mp4\"]", "after": "[\"mp4\",\"m3u8\"]"],
                ["field": "sizeLimit", "before": "1024", "after": "2048"],
            ],
        ],
        "riskFlags": [
            ["code": "hosts-expanded", "severity": "warning", "detail": "juejin.cn"],
            ["code": "path-prefix-removed", "severity": "warning", "detail": "/entry/"],
            ["code": "new-actions", "severity": "warning", "detail": "followUser"],
            ["code": "download-rules-changed", "severity": "warning", "detail": "allowedExtensions, sizeLimit"],
        ],
        "truncated": false,
    ]

    var body: some View {
        DPPAdapterHistoryDiffSheet(
            adapterName: "Discourse",
            targetID: "backup-20261218-154000-1234abcd",
            injected: fixture)
    }
}
