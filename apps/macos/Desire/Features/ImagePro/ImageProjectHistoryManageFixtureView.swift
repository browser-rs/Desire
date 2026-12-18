import SwiftUI

/// 离屏快照夹具（`imageprojecthistorymanage`）：固定有效/无效历史与管理按钮。
struct ImageProjectHistoryManageFixtureView: View {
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
            HStack(spacing: 8) {
                Text(String(format: String(localized: "Backup history (%lld)"), 3))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text(String(format: String(localized: "Valid %lld · Invalid %lld · %@"),
                            2, 1, ByteCountFormatter.string(fromByteCount: 42_000_000, countStyle: .file)))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(String(localized: "Clear Invalid")) {}
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
            }
            VStack(alignment: .leading, spacing: 5) {
                historyRow(date: "2026-12-18 15:40", detail: "12 files · 18 MB", valid: true)
                historyRow(date: "2026-12-18 14:05", detail: "11 files · 24 MB", valid: true)
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                    Text(String(localized: "Invalid backup"))
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                    Spacer()
                    Button(String(localized: "Delete")) {}
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                }
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("image.project.history.manage.fixture")
    }

    private func historyRow(date: String, detail: String, valid: Bool) -> some View {
        HStack(spacing: 6) {
            Text(verbatim: date)
                .font(.system(size: 10.5, design: .monospaced))
            Text(verbatim: detail)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            Spacer()
            Button(String(localized: "Restore…")) {}
                .buttonStyle(.bordered)
                .controlSize(.mini)
            Button(String(localized: "Save Copy…")) {}
                .buttonStyle(.bordered)
                .controlSize(.mini)
            Image(systemName: "trash")
                .font(.system(size: 9.5))
                .foregroundStyle(.red.opacity(0.7))
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
    }
}
