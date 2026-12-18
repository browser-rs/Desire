import SwiftUI

/// 离屏快照夹具（`skillhistory`）：固定 tree + legacy 版本与文件变更（v0.9.38 A-09）。
struct SkillHistoryFixtureView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "clock.arrow.circlepath")
                    .foregroundStyle(.secondary)
                Text(String(format: String(localized: "Version History · %@"), "my-skill"))
                    .font(.system(size: 13.5, weight: .semibold))
                Spacer()
            }
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "2026-12-18 10:15:22")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                        Text(String(format: String(localized: "%lld files · %lld bytes"), 3, 1280))
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    .padding(7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 6)
                        .fill(Color(nsColor: .controlBackgroundColor).opacity(0.5)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "2026-12-17 18:02:01")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                        Text(String(format: String(localized: "%lld files · %lld bytes"), 2, 760))
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    .padding(7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(width: 220, alignment: .leading)
                Divider()
                VStack(alignment: .leading, spacing: 5) {
                    Text(String(localized: "Files"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        Text(String(localized: "changed"))
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.orange)
                            .frame(width: 54, alignment: .leading)
                        Text("reference.md")
                            .font(.system(size: 10, design: .monospaced))
                    }
                    HStack(spacing: 6) {
                        Text(String(localized: "added"))
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.green)
                            .frame(width: 54, alignment: .leading)
                        Text("notes.txt")
                            .font(.system(size: 10, design: .monospaced))
                    }
                    HStack(spacing: 6) {
                        Text(String(localized: "removed"))
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.red)
                            .frame(width: 54, alignment: .leading)
                        Text("old-notes.md")
                            .font(.system(size: 10, design: .monospaced))
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("skill.history.fixture")
    }
}
