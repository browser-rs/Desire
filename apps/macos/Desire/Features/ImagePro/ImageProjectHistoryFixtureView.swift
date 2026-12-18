import SwiftUI

/// 离屏快照夹具（`imageprojecthistory`）：固定 .desimage 多代备份历史（v0.9.38 I-09）。
struct ImageProjectHistoryFixtureView: View {
    private let rows: [(date: String, files: Int, bytes: String, valid: Bool)]

    init() {
        rows = [
            ("2026-12-17 09:10", 6, "2.4 MB", true),
            ("2026-12-16 21:05", 6, "2.4 MB", true),
            ("2026-12-15 12:00", 4, "1.1 MB", true),
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "cross.case")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Project Health"))
                        .font(.headline)
                    Text(verbatim: "demo.desimage")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            Divider()
            Text(String(format: String(localized: "Backup history (%lld)"), rows.count))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 8) {
                        Text(verbatim: row.date)
                            .font(.system(size: 10.5, design: .monospaced))
                        Text(String(format: String(localized: "%lld files · %@"), row.files, row.bytes))
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(String(localized: "Restore…")) {}
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                    }
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 6)
                        .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
                }
            }
            Text(String(localized: "The current project is kept as the .bak backup; the selected history version becomes the project."))
                .font(.caption)
                .foregroundStyle(.tertiary)
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("image.project.history.fixture")
    }
}
