import SwiftUI

/// 离屏快照夹具（v0.9.36 B-06）：固定 manifest 评估，不读用户扩展。
struct ExtensionCapabilityFixtureView: View {
    let capability: ExtensionCapabilityCore.Assessment
    let rows: [ExtensionCapabilityCore.Capability]

    init() {
        let declared = ["storage", "tabs", "nativeMessaging", "noSuchPermission"]
        let optional = ["bookmarks"]
        let hosts = ["<all_urls>"]
        capability = ExtensionCapabilityCore.assess(
            declared: declared, hosts: hosts, optional: optional)
        rows = capability.rows
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "puzzlepiece.extension")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Extension capability contract"))
                        .font(.headline)
                    Text(String(localized: "Declared permissions, runtime enforcement and unsupported capabilities"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(String(localized: "Legacy: \(capability.legacyMode ? "yes" : "no")"))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                let supportLabel: String = row.supported
                    ? String(localized: "supported")
                    : String(localized: "not supported")
                let enforceLabel: String = row.runtimeEnforced
                    ? String(localized: "runtime enforced")
                    : String(localized: "not enforced")
                let scopeLabel: String = row.hostScoped
                    ? String(localized: "host scoped") : ""
                HStack(spacing: 8) {
                    Image(systemName: row.supported ? "checkmark.shield" : "xmark.octagon")
                        .foregroundStyle(row.supported ? Color.green : Color.orange)
                    Text(row.permission)
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .frame(width: 150, alignment: .leading)
                    Text(supportLabel)
                        .font(.system(size: 9.5))
                        .foregroundStyle(row.supported ? Color.secondary : Color.orange)
                        .frame(width: 84, alignment: .leading)
                    Text(enforceLabel)
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.secondary)
                        .frame(width: 110, alignment: .leading)
                    Text(scopeLabel)
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.secondary)
                    Spacer(minLength: 0)
                }
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
            }
            if !capability.warnings.isEmpty {
                Text(String(localized: "Warnings: \(capability.warnings.joined(separator: ", "))"))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.orange)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("extensions.capabilities.sheet")
    }
}
